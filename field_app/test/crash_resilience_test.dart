import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ibis_rice_field_app/config/theme.dart';
import 'package:ibis_rice_field_app/database/app_database.dart';
import 'package:ibis_rice_field_app/database/config_dao.dart';
import 'package:ibis_rice_field_app/models/farmer_profile.dart';
import 'package:ibis_rice_field_app/models/purchase_record.dart';
import 'package:ibis_rice_field_app/models/specs_record.dart';
import 'package:ibis_rice_field_app/models/transport_record.dart';
import 'package:ibis_rice_field_app/services/api_service.dart';
import 'package:ibis_rice_field_app/services/auth_service.dart';
import 'package:ibis_rice_field_app/services/sync_service.dart';
import 'package:ibis_rice_field_app/utils/safe_parse.dart';
import 'package:ibis_rice_field_app/views/farmers/farmer_form_screen.dart';
import 'package:ibis_rice_field_app/views/home_dashboard.dart';
import 'package:ibis_rice_field_app/widgets/bank_document_preview.dart';
import 'package:ibis_rice_field_app/widgets/safe_media_image.dart';

void main() {
  group('SafeParse & Defensive Model Deserialization', () {
    test('handles numeric strings, nulls, NaN, and malformed JSON/dates without throwing', () {
      expect(SafeParse.toDouble('13.5'), 13.5);
      expect(SafeParse.toDouble(1750), 1750.0);
      expect(SafeParse.toDouble(double.nan, 1.0), 1.0);
      expect(SafeParse.toDouble('invalid', 2.5), 2.5);
      expect(SafeParse.toNullableDouble(''), isNull);
      expect(SafeParse.toNullableDouble('75.2'), 75.2);
      expect(SafeParse.toInt('42'), 42);
      expect(SafeParse.toInt('42.9'), 42);
      expect(SafeParse.toBool('true'), isTrue);
      expect(SafeParse.toBool(1), isTrue);
      expect(SafeParse.toBool(0), isFalse);
      expect(SafeParse.tryJsonDecode('<html>502 Bad Gateway</html>'), isNull);
      expect(SafeParse.tryDecodeBase64Image('not-valid-base64!!!'), isNull);
      expect(SafeParse.tryDecodeBase64Image('data:image/png;base64'), isNull);
      expect(SafeParse.tryDecodeBase64Image('/uploads/doc_123.jpg'), isNull);
      expect(SafeParse.isPdfDocument('/uploads/receipt.pdf'), isTrue);
      expect(SafeParse.isPdfDocument('/uploads/photo.jpg'), isFalse);

      // Corrupted SQLite map rows must not crash model factories
      final spec = SpecsRecord.fromMap({
        'id': 's1',
        'familyCode': 'TB001',
        'farmerName': 'Test',
        'village': 'Sambou',
        'paddyType': 'Phka Rumduol',
        'selectedGrade': 'A1',
        'moisture': '13.5',
        'foreignMatter': null,
        'wholeGrain': '75',
        'basePrice': '1750',
        'finalPrice': '1750',
        'createdAt': 'not-a-date',
        'isValid': 1,
        'isSynced': 0,
      });
      expect(spec.moisture, 13.5);
      expect(spec.wholeGrain, 75.0);
      expect(spec.basePrice, 1750.0);

      final purchase = PurchaseRecord.fromMap({
        'id': 'p1',
        'familyCode': 'TB001',
        'farmerName': 'Test',
        'village': 'Sambou',
        'variety': 'Phka Rumduol',
        'grade': 'A1',
        'standardPrice': '1750',
        'finalPrice': '1750',
        'sackWeightsJson': '{corrupt-json',
        'totalWeight': '500',
        'totalPayment': '875000',
        'netPayment': '875000',
        'createdAt': 'invalid',
      });
      expect(purchase.totalWeight, 500.0);
      expect(purchase.sacks, 0);

      final transport = TransportRecord.fromMap({
        'id': 't1',
        'driverName': 'Sok',
        'plateNumber': '3A-2727',
        'totalSacks': '20',
        'totalFieldWeight': '1800',
        'selectedPurchaseIdsJson': 'not-json',
        'createdAt': null,
      });
      expect(transport.totalSacks, 20);
      expect(transport.selectedPurchaseIds, isEmpty);
    });
  });

  group('Network Interruption, SQLite CursorWindow & Large Dataset Stress Tests', () {
    setUp(() {
      AppDatabase.useInMemoryForTest = true;
      AppDatabase.instance.clearInMemoryForTest();
      SharedPreferences.setMockInitialValues({
        AuthService.keyIsLoggedIn: true,
        AuthService.keyUserId: 'user_field_1',
        AuthService.keyUserName: 'piseth',
        AuthService.keyUserRole: 'FIELD',
        AuthService.keyAssignedProvinces: 'All',
      });
    });

    tearDown(() {
      AppDatabase.instance.clearInMemoryForTest();
      AppDatabase.useInMemoryForTest = false;
    });

    test('preserves all unsynced local records when network drops, times out, or returns gateway HTML', () async {
      await AppDatabase.instance.insertSpecs(
        SpecsRecord(
          id: 'offline_spec_1',
          familyCode: 'TB001',
          farmerName: 'Offline Farmer 1',
          village: 'Sambou',
          paddyType: 'Phka Rumduol',
          selectedGrade: 'A1',
          moisture: 13.0,
          foreignMatter: 2.0,
          isValid: true,
          basePrice: 1750,
          finalPrice: 1750,
          createdAt: DateTime(2026, 12, 10, 9, 0),
          isSynced: false,
        ),
      );
      await AppDatabase.instance.insertFarmer(
        FarmerProfile(
          id: 'offline_farmer_1',
          familyCode: 'TB001',
          farmerName: 'Offline Farmer 1',
          village: 'Sambou',
          paymentMethod: 'Bank Transfer',
          bankName: 'ABA Bank',
          accountNumber: '001234567',
          accountHolder: 'Offline Farmer 1',
          createdAt: DateTime(2026, 12, 10, 9, 5),
          isSynced: false,
        ),
      );

      // Simulate flaky rural network: SocketException, TimeoutException, and Cloudflare 502 HTML
      int callCount = 0;
      final flakyClient = MockClient((request) async {
        callCount++;
        if (callCount == 1) {
          throw const SocketException('Network unreachable');
        }
        if (callCount == 2) {
          throw TimeoutException('Connection timed out');
        }
        return http.Response('<html><body>502 Bad Gateway</body></html>', 502);
      });

      final syncService = SyncService(apiService: ApiService(client: flakyClient));
      final result = await syncService.syncAllOfflineRecords();

      expect(result.syncedCount, 0);
      expect(result.errorCount, greaterThan(0));

      // Verify 100% of unsynced local data is preserved intact
      final specs = await AppDatabase.instance.getAllSpecs();
      final farmers = await AppDatabase.instance.getAllFarmers();
      expect(specs.length, 1);
      expect(specs.first.isSynced, isFalse);
      expect(specs.first.familyCode, 'TB001');
      expect(farmers.length, 1);
      expect(farmers.first.isSynced, isFalse);
      expect(farmers.first.accountNumber, '001234567');
    });

    test('sanitizes >1.4MB inline Base64 blobs to prevent Android SQLite CursorWindow crashes while keeping record data', () async {
      final giantBase64 = 'data:image/jpeg;base64,${'A' * (AppDatabase.maxInlineDataUrlChars + 5000)}';
      await AppDatabase.instance.insertFarmer(
        FarmerProfile(
          id: 'farmer_big_blob',
          familyCode: 'TB888',
          farmerName: 'Safe Farmer',
          village: 'Sambou',
          paymentMethod: 'Bank Transfer',
          bankName: 'Wing Bank',
          accountNumber: '5018188007773553',
          accountHolder: 'Safe Farmer',
          bankDocumentUrl: giantBase64,
          createdAt: DateTime(2026, 12, 10, 10, 0),
          isSynced: false,
        ),
      );

      final farmers = await AppDatabase.instance.getAllFarmers();
      expect(farmers.length, 1);
      expect(farmers.first.familyCode, 'TB888');
      expect(farmers.first.accountNumber, '5018188007773553');
      expect(farmers.first.bankDocumentUrl, isNull); // Giant inline blob stripped safely
      expect(farmers.first.isSynced, isFalse); // Operational record & sync flag intact
    });

    test('SyncService prefers server compact /uploads/ URL over Base64 when farmer POST succeeds', () async {
      await AppDatabase.instance.insertFarmer(
        FarmerProfile(
          id: 'farmer_inline_sig',
          familyCode: 'TB050',
          farmerName: 'Sokha',
          village: 'Sambou',
          paymentMethod: 'Bank Transfer',
          bankName: 'ABA Bank',
          accountNumber: '000987654',
          accountHolder: 'Sokha',
          bankDocumentUrl: 'data:image/jpeg;base64,iVBORw0KGgo=',
          createdAt: DateTime(2026, 12, 10, 11, 0),
          isSynced: false,
        ),
      );

      final mockClient = MockClient((request) async {
        if (request.method == 'POST' && request.url.path == '/api/farmers') {
          return http.Response(
            jsonEncode({
              'id': 'srv_farmer_50',
              'bankDocumentUrl': '/uploads/doc_compact_50.jpg',
            }),
            201,
          );
        }
        return http.Response('[]', 200);
      });

      final syncService = SyncService(apiService: ApiService(client: mockClient));
      final res = await syncService.syncAllOfflineRecords();

      expect(res.errorCount, 0);
      expect(res.syncedCount, 1);

      final farmers = await AppDatabase.instance.getAllFarmers();
      expect(farmers.length, 1);
      expect(farmers.first.isSynced, isTrue);
      expect(farmers.first.bankDocumentUrl, '/uploads/doc_compact_50.jpg');
    });

    test('handles 500 shared Specs + 500 shared Farmers with batched DB notification and deduplicated concurrent calls', () async {
      final largeSpecs = List.generate(
        500,
        (i) => {
          'id': 'srv_s_$i',
          'familyCode': 'TB${i.toString().padLeft(3, '0')}',
          'farmerName': 'Farmer $i',
          'village': 'Sambou',
          'paddyType': 'Phka Rumduol',
          'selectedGrade': 'A1',
          'moisture': '13.2', // Test stringified numbers too
          'foreignMatter': 1.5,
          'wholeGrain': '76.5',
          'basePrice': 1750,
          'finalPrice': 1750,
          'isValid': true,
          'createdAt': '2026-12-10T08:00:00.000Z',
        },
      );
      final largeFarmers = List.generate(
        500,
        (i) => {
          'id': 'srv_f_$i',
          'familyCode': 'TB${i.toString().padLeft(3, '0')}',
          'farmerName': 'Farmer $i',
          'village': 'Sambou',
          'paymentMethod': 'Bank Transfer',
          'bankName': 'ABA Bank',
          'accountNumber': '0000${i.toString().padLeft(6, '0')}',
          'accountHolder': 'Farmer $i',
          'relationship': 'Self',
          'bankDocumentUrl': '/uploads/doc_$i.jpg',
          'createdAt': '2026-12-10T08:00:00.000Z',
        },
      );

      int specsHits = 0;
      int farmersHits = 0;
      final mockClient = MockClient((request) async {
        await Future<void>.delayed(const Duration(milliseconds: 25));
        if (request.url.path == '/api/specs') {
          specsHits++;
          return http.Response(jsonEncode(largeSpecs), 200);
        }
        if (request.url.path == '/api/farmers') {
          farmersHits++;
          return http.Response(jsonEncode(largeFarmers), 200);
        }
        return http.Response('[]', 200);
      });

      int dbNotifyCount = 0;
      void onDbNotify() => dbNotifyCount++;
      AppDatabase.instance.dbChangeNotifier.addListener(onDbNotify);
      addTearDown(() => AppDatabase.instance.dbChangeNotifier.removeListener(onDbNotify));

      final syncService = SyncService(apiService: ApiService(client: mockClient));

      // Fire 3 concurrent downloads (simulating rapid startup/reopen overlap)
      final results = await Future.wait([
        syncService.downloadSharedFieldRecords(),
        syncService.downloadSharedFieldRecords(),
        syncService.downloadSharedFieldRecords(),
      ]);

      // Deduplicated to a single server round-trip
      expect(specsHits, 1);
      expect(farmersHits, 1);
      expect(results.first.specsCount, 500);
      expect(results.first.farmersCount, 500);
      // Single batched DB notification instead of 1,000 individual rebuilds!
      expect(dbNotifyCount, 1);

      expect((await AppDatabase.instance.getAllSpecs()).length, 500);
      expect((await AppDatabase.instance.getAllFarmers()).length, 500);
    });
  });

  group('UI Memory Safety & Lazy Virtualization Tests', () {
    setUp(() {
      AppDatabase.useInMemoryForTest = true;
      AppDatabase.instance.clearInMemoryForTest();
      ConfigDao.instance.resetToDefaultsForTest();
      SharedPreferences.setMockInitialValues({
        AuthService.keyIsLoggedIn: true,
        AuthService.keyUserId: 'user_field_1',
        AuthService.keyUserName: 'piseth',
        AuthService.keyUserRole: 'FIELD',
        AuthService.keyAssignedProvinces: 'All',
      });
    });

    tearDown(() {
      AppDatabase.instance.clearInMemoryForTest();
      AppDatabase.useInMemoryForTest = false;
    });

    testWidgets('FarmerFormScreen renders 250 remote-photo farmers smoothly without eager Image.network storm', (WidgetTester tester) async {
      final farmers = List.generate(
        250,
        (i) => FarmerProfile(
          id: 'f_$i',
          serverRecordId: 'srv_f_$i',
          familyCode: 'TB${i.toString().padLeft(3, '0')}',
          farmerName: 'Farmer $i',
          village: 'Sambou',
          paymentMethod: 'Bank Transfer',
          bankName: 'ABA Bank',
          accountNumber: '0000${i.toString().padLeft(6, '0')}',
          accountHolder: 'Farmer $i',
          bankDocumentUrl: '/uploads/passbook_$i.jpg',
          createdAt: DateTime(2026, 12, 10).subtract(Duration(minutes: i)),
          isSynced: true,
        ),
      );
      await AppDatabase.instance.upsertFarmersBatch(farmers, notify: false);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(body: FarmerFormScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('250 Profiles'), findsOneWidget);
      // Must NOT instantiate Image widgets for remote passbooks in list rows (prevents OOM!)
      expect(find.byType(Image), findsNothing);
      // Lightweight deferred badge icon is shown instead, and only for visible virtualized rows
      expect(find.byIcon(Icons.photo_library_outlined), findsWidgets);
      expect(tester.widgetList(find.byType(ListTile)).length, lessThan(25));
    });

    testWidgets('SafeMediaImage & BankDocumentPreview handle malformed Base64, missing files, and PDFs without crashing', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const Scaffold(
            body: Column(
              children: [
                SafeMediaImage(source: 'corrupt-base64!!!', width: 60, height: 60),
                SafeMediaImage(source: 'data:image/png;base64', width: 60, height: 60),
                SafeMediaImage(source: '/nonexistent/local/file.jpg', width: 60, height: 60),
                SafeMediaImage(source: '/uploads/warehouse_receipt.pdf', width: 60, height: 60),
                BankDocumentPreview(imagePath: '/uploads/passbook.jpg', size: 40, deferRemoteLoad: true),
                BankDocumentPreview(imagePath: '/uploads/doc.pdf', size: 40),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(find.byIcon(Icons.picture_as_pdf), findsNWidgets(2));
      expect(find.byIcon(Icons.photo_library_outlined), findsOneWidget);
    });

    testWidgets('HomeDashboard lazy-mounts only Specs tab at launch and mounts other tabs on demand', (WidgetTester tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.darkTheme,
          home: const HomeDashboard(),
        ),
      );
      await tester.pump();

      // Specs tab is mounted; Farmers tab is NOT mounted yet on launch
      expect(find.text('Quality Specs Inspection Entry'), findsOneWidget);
      expect(find.byType(FarmerFormScreen), findsNothing);

      // Tap Farmers tab -> mounts cleanly
      await tester.tap(find.text('Farmers'));
      await tester.pump();
      expect(find.byType(FarmerFormScreen), findsOneWidget);
    });
  });
}
