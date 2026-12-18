import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';
import '../models/specs_record.dart';
import '../models/farmer_profile.dart';
import '../models/purchase_record.dart';
import '../models/transport_record.dart';

class AppDatabase {
  static final AppDatabase instance = AppDatabase._init();
  static Database? _database;
  static Future<Database>? _dbInitFuture;

  /// Android's SQLite CursorWindow has a hard 2 MB per-row limit.
  /// Never persist an inline `data:` Base64 string above 1.4 MB into SQLite
  /// (local file paths and `/uploads/...` server URLs are tiny and unaffected).
  static const int maxInlineDataUrlChars = 1400000;

  @visibleForTesting
  static bool useInMemoryForTest = false;

  bool get _useInMemory => kIsWeb || useInMemoryForTest;

  @visibleForTesting
  void clearInMemoryForTest() {
    _webSpecs.clear();
    _webFarmers.clear();
    _webPurchases.clear();
    _webTransports.clear();
  }

  /// Strips oversized inline Base64 data URIs (>1.4 MB) before writing to SQLite
  /// so a single photo can never trigger Android's fatal `SQLiteBlobTooBigException`.
  static String? sanitizeInlineMediaForSqlite(String? value) {
    if (value == null) return null;
    if (value.startsWith('data:') && value.length > maxInlineDataUrlChars) {
      debugPrint('⚠️ Skipped persisting oversized inline media (${value.length} chars) into SQLite to protect CursorWindow.');
      return null;
    }
    return value;
  }

  /// Notifies listeners (e.g. HomeDashboard & Form Screens) whenever local SQLite records change
  final ValueNotifier<int> dbChangeNotifier = ValueNotifier<int>(0);

  void notifyDbChanged() {
    dbChangeNotifier.value++;
  }

  // In-Memory Storage Fallback for Web platform & Unit Tests
  final List<SpecsRecord> _webSpecs = [];
  final List<FarmerProfile> _webFarmers = [];
  final List<PurchaseRecord> _webPurchases = [];
  final List<TransportRecord> _webTransports = [];

  AppDatabase._init();

  /// Thread/async-safe singleton database getter.
  /// Shares a single initialization Future so concurrent startup queries
  /// never call `openDatabase()` simultaneously.
  Future<Database?> get database async {
    if (_useInMemory) return null;
    if (_database != null && _database!.isOpen) return _database!;
    _dbInitFuture ??= _initDB('ibis_field_local.db').then((db) {
      _database = db;
      return db;
    }).catchError((Object err, StackTrace stack) {
      _dbInitFuture = null;
      Error.throwWithStackTrace(err, stack);
    });
    return _dbInitFuture!;
  }

  Future<Database> _initDB(String filePath) async {
    final dbPath = await getDatabasesPath();
    final path = join(dbPath, filePath);

    return await openDatabase(
      path,
      version: 7,
      onConfigure: (db) async {
        try {
          await db.rawQuery('PRAGMA busy_timeout = 5000');
        } catch (e) {
          debugPrint('SQLite PRAGMA busy_timeout skipped: $e');
        }
      },
      onCreate: _createDB,
      onUpgrade: _onUpgrade,
    );
  }

  Future _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      try {
        await db.execute('ALTER TABLE purchase_records ADD COLUMN premiumDescription TEXT');
        await db.execute('ALTER TABLE purchase_records ADD COLUMN additionalPremium REAL DEFAULT 0.0');
      } catch (e) {
        debugPrint('Migration error or column exists: $e');
      }
    }
    if (oldVersion < 3) {
      try {
        await db.execute('ALTER TABLE transport_records ADD COLUMN notes TEXT');
        await db.execute('ALTER TABLE transport_records ADD COLUMN status TEXT DEFAULT "EN_ROUTE"');
      } catch (e) {
        debugPrint('Migration v3 error or column exists: $e');
      }
    }
    if (oldVersion < 4) {
      try {
        await db.execute('ALTER TABLE quality_specs ADD COLUMN impurity REAL');
      } catch (e) {
        debugPrint('Migration v4 error or column exists: $e');
      }
    }
    if (oldVersion < 5) {
      try {
        await db.execute('DELETE FROM quality_specs');
        await db.execute('DELETE FROM farmer_profiles');
        await db.execute('DELETE FROM purchase_records');
        await db.execute('DELETE FROM transport_records');
        debugPrint('🧹 Migration v5: Purged old local test database records for clean fresh start.');
      } catch (e) {
        debugPrint('Migration v5 error: $e');
      }
    }
    if (oldVersion < 6) {
      try {
        await db.execute('ALTER TABLE transport_records ADD COLUMN truckPhotoUrl TEXT');
      } catch (e) {
        debugPrint('Migration v6 error or column exists: $e');
      }
    }
    if (oldVersion < 7) {
      try {
        await db.execute('ALTER TABLE transport_records ADD COLUMN driverSignature TEXT');
      } catch (e) {
        debugPrint('Migration v7 error or column exists: $e');
      }
    }
  }

  Future _createDB(Database db, int version) async {
    const idType = 'TEXT PRIMARY KEY';
    const textType = 'TEXT NOT NULL';
    const nullableText = 'TEXT';
    const intType = 'INTEGER NOT NULL';
    const realType = 'REAL NOT NULL';

    await db.execute('''
      CREATE TABLE quality_specs (
        id $idType,
        serverRecordId $nullableText,
        familyCode $textType,
        farmerName $textType,
        village $textType,
        paddyType $textType,
        selectedGrade $textType,
        isOrganic $intType,
        moisture $realType,
        foreignMatter $realType,
        wholeGrain REAL,
        brokenRice REAL,
        impurity REAL,
        isValid $intType,
        basePrice $realType,
        organicBonus $realType,
        finalPrice $realType,
        createdAt $textType,
        isSynced $intType,
        syncError $nullableText
      )
    ''');

    await db.execute('''
      CREATE TABLE farmer_profiles (
        id $idType,
        serverRecordId $nullableText,
        familyCode $textType,
        farmerName $textType,
        village $textType,
        phone $nullableText,
        paymentMethod $textType,
        bankName $nullableText,
        accountNumber $nullableText,
        accountHolder $nullableText,
        relationship $textType,
        bankDocumentUrl $nullableText,
        createdAt $textType,
        isSynced $intType,
        syncError $nullableText
      )
    ''');

    await db.execute('''
      CREATE TABLE purchase_records (
        id $idType,
        serverRecordId $nullableText,
        familyCode $textType,
        farmerName $textType,
        village $textType,
        variety $textType,
        grade $textType,
        standardPrice $realType,
        additionalPrice $realType,
        finalPrice $realType,
        sackWeightsJson $textType,
        totalWeight $realType,
        totalPayment $realType,
        seedBorrowed $realType,
        seedRepayment $realType,
        seedDeduction $realType,
        additionalPremium $realType,
        netPayment $realType,
        signatureFarmer $nullableText,
        signatureStaff $nullableText,
        specsRecordId $nullableText,
        transportRecordId $nullableText,
        status $textType,
        createdAt $textType,
        isSynced $intType,
        syncError $nullableText
      )
    ''');

    await db.execute('''
      CREATE TABLE transport_records (
        id $idType,
        serverRecordId $nullableText,
        driverName $textType,
        plateNumber $textType,
        mobileNumber $nullableText,
        truckCleaned $intType,
        truckPhotoUrl $nullableText,
        driverSignature $nullableText,
        loadingLocation $textType,
        destinationWarehouse $textType,
        notes $nullableText,
        totalSacks $intType,
        totalFieldWeight $realType,
        selectedPurchaseIdsJson $textType,
        status $nullableText,
        createdAt $textType,
        isSynced $intType,
        syncError $nullableText
      )
    ''');
  }

  /// Safely maps a list of SQLite rows, skipping only individually unreadable rows
  /// rather than crashing the entire table query.
  List<T> _mapRowsSafely<T>(List<Map<String, dynamic>> rows, T Function(Map<String, dynamic>) mapper, String table) {
    final result = <T>[];
    for (final row in rows) {
      try {
        result.add(mapper(row));
      } catch (e) {
        debugPrint('⚠️ Skipping malformed row in $table (id=${row['id']}): $e');
      }
    }
    return result;
  }

  /// Data-safe fallback reader when Android throws `SQLiteBlobTooBigException`
  /// because a legacy row contains a >2 MB Base64 photo inside a blob/text column.
  /// Reads rows one-by-one and omits only the oversized media column for that specific row,
  /// preserving 100% of operational & unsynced data without crashing.
  Future<List<Map<String, dynamic>>> _queryRowsWithCursorFallback(
    Database db, {
    required String table,
    required List<String> safeColumnsWithoutBlob,
  }) async {
    try {
      return await db.query(table, orderBy: 'createdAt DESC');
    } catch (e) {
      debugPrint('⚠️ Bulk query on $table failed (likely CursorWindow >2MB row): $e. Falling back to row-by-row recovery.');
      final idRows = await db.query(table, columns: ['id'], orderBy: 'createdAt DESC');
      final recovered = <Map<String, dynamic>>[];
      for (final idRow in idRows) {
        final rowId = idRow['id']?.toString();
        if (rowId == null || rowId.isEmpty) continue;
        try {
          final fullRows = await db.query(table, where: 'id = ?', whereArgs: [rowId], limit: 1);
          if (fullRows.isNotEmpty) recovered.add(fullRows.first);
        } catch (rowErr) {
          debugPrint('⚠️ Recovering oversized $table row $rowId without giant media blob: $rowErr');
          try {
            final safeRows = await db.query(
              table,
              columns: safeColumnsWithoutBlob,
              where: 'id = ?',
              whereArgs: [rowId],
              limit: 1,
            );
            if (safeRows.isNotEmpty) recovered.add(safeRows.first);
          } catch (innerErr) {
            debugPrint('⚠️ Unable to recover row $rowId in $table: $innerErr');
          }
        }
      }
      return recovered;
    }
  }

  // --- Quality Specs ---
  Future<void> insertSpecs(SpecsRecord record, {bool notify = true}) async {
    if (_useInMemory) {
      _webSpecs.removeWhere((e) => e.id == record.id);
      _webSpecs.add(record);
      if (notify) notifyDbChanged();
      return;
    }
    final db = await instance.database;
    await db!.insert('quality_specs', record.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
    if (notify) notifyDbChanged();
  }

  Future<void> upsertSpecsBatch(List<SpecsRecord> records, {bool notify = true}) async {
    if (records.isEmpty) return;
    if (_useInMemory) {
      for (final record in records) {
        _webSpecs.removeWhere((e) => e.id == record.id);
        _webSpecs.add(record);
      }
      if (notify) notifyDbChanged();
      return;
    }
    final db = await instance.database;
    final batch = db!.batch();
    for (final record in records) {
      batch.insert('quality_specs', record.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
    if (notify) notifyDbChanged();
  }

  Future<List<SpecsRecord>> getAllSpecs() async {
    if (_useInMemory) {
      final copy = List<SpecsRecord>.from(_webSpecs);
      copy.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return copy;
    }
    final db = await instance.database;
    final result = await db!.query('quality_specs', orderBy: 'createdAt DESC');
    return _mapRowsSafely(result, SpecsRecord.fromMap, 'quality_specs');
  }

  Future<void> deleteSpecs(String id, {bool notify = true}) async {
    if (_useInMemory) {
      _webSpecs.removeWhere((e) => e.id == id);
      if (notify) notifyDbChanged();
      return;
    }
    final db = await instance.database;
    await db!.delete('quality_specs', where: 'id = ?', whereArgs: [id]);
    if (notify) notifyDbChanged();
  }

  // --- Farmer Profiles ---
  Future<void> insertFarmer(FarmerProfile record, {bool notify = true}) async {
    final safeMap = record.toMap();
    safeMap['bankDocumentUrl'] = sanitizeInlineMediaForSqlite(record.bankDocumentUrl);

    if (_useInMemory) {
      final sanitized = FarmerProfile.fromMap(safeMap);
      _webFarmers.removeWhere((e) => e.id == sanitized.id);
      _webFarmers.add(sanitized);
      if (notify) notifyDbChanged();
      return;
    }
    final db = await instance.database;
    await db!.insert('farmer_profiles', safeMap, conflictAlgorithm: ConflictAlgorithm.replace);
    if (notify) notifyDbChanged();
  }

  Future<void> upsertFarmersBatch(List<FarmerProfile> records, {bool notify = true}) async {
    if (records.isEmpty) return;
    if (_useInMemory) {
      for (final record in records) {
        final safeMap = record.toMap();
        safeMap['bankDocumentUrl'] = sanitizeInlineMediaForSqlite(record.bankDocumentUrl);
        final sanitized = FarmerProfile.fromMap(safeMap);
        _webFarmers.removeWhere((e) => e.id == sanitized.id);
        _webFarmers.add(sanitized);
      }
      if (notify) notifyDbChanged();
      return;
    }
    final db = await instance.database;
    final batch = db!.batch();
    for (final record in records) {
      final safeMap = record.toMap();
      safeMap['bankDocumentUrl'] = sanitizeInlineMediaForSqlite(record.bankDocumentUrl);
      batch.insert('farmer_profiles', safeMap, conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await batch.commit(noResult: true);
    if (notify) notifyDbChanged();
  }

  Future<List<FarmerProfile>> getAllFarmers() async {
    if (_useInMemory) {
      final copy = List<FarmerProfile>.from(_webFarmers);
      copy.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return copy;
    }
    final db = await instance.database;
    final result = await _queryRowsWithCursorFallback(
      db!,
      table: 'farmer_profiles',
      safeColumnsWithoutBlob: const [
        'id',
        'serverRecordId',
        'familyCode',
        'farmerName',
        'village',
        'phone',
        'paymentMethod',
        'bankName',
        'accountNumber',
        'accountHolder',
        'relationship',
        'createdAt',
        'isSynced',
        'syncError',
      ],
    );
    return _mapRowsSafely(result, FarmerProfile.fromMap, 'farmer_profiles');
  }

  Future<void> deleteFarmer(String id, {bool notify = true}) async {
    if (_useInMemory) {
      _webFarmers.removeWhere((e) => e.id == id);
      if (notify) notifyDbChanged();
      return;
    }
    final db = await instance.database;
    await db!.delete('farmer_profiles', where: 'id = ?', whereArgs: [id]);
    if (notify) notifyDbChanged();
  }

  // --- Purchase Records ---
  Future<void> insertPurchase(PurchaseRecord record, {bool notify = true}) async {
    final safeMap = record.toMap();
    safeMap['signatureFarmer'] = sanitizeInlineMediaForSqlite(record.signatureFarmer);
    safeMap['signatureStaff'] = sanitizeInlineMediaForSqlite(record.signatureStaff);

    if (_useInMemory) {
      final sanitized = PurchaseRecord.fromMap(safeMap);
      _webPurchases.removeWhere((e) => e.id == sanitized.id);
      _webPurchases.add(sanitized);
      if (notify) notifyDbChanged();
      return;
    }
    final db = await instance.database;
    await db!.insert('purchase_records', safeMap, conflictAlgorithm: ConflictAlgorithm.replace);
    if (notify) notifyDbChanged();
  }

  Future<List<PurchaseRecord>> getAllPurchases() async {
    if (_useInMemory) {
      final copy = List<PurchaseRecord>.from(_webPurchases);
      copy.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return copy;
    }
    final db = await instance.database;
    final result = await _queryRowsWithCursorFallback(
      db!,
      table: 'purchase_records',
      safeColumnsWithoutBlob: const [
        'id',
        'serverRecordId',
        'familyCode',
        'farmerName',
        'village',
        'variety',
        'grade',
        'standardPrice',
        'additionalPrice',
        'finalPrice',
        'sackWeightsJson',
        'totalWeight',
        'totalPayment',
        'seedBorrowed',
        'seedRepayment',
        'seedDeduction',
        'additionalPremium',
        'netPayment',
        'specsRecordId',
        'transportRecordId',
        'status',
        'createdAt',
        'isSynced',
        'syncError',
      ],
    );
    return _mapRowsSafely(result, PurchaseRecord.fromMap, 'purchase_records');
  }

  Future<void> deletePurchase(String id, {bool notify = true}) async {
    if (_useInMemory) {
      _webPurchases.removeWhere((e) => e.id == id);
      if (notify) notifyDbChanged();
      return;
    }
    final db = await instance.database;
    await db!.delete('purchase_records', where: 'id = ?', whereArgs: [id]);
    if (notify) notifyDbChanged();
  }

  Future<List<PurchaseRecord>> getPurchasesForTransport(String transportId, [List<String>? selectedIds]) async {
    final all = await getAllPurchases();
    final idSet = <String>{if (selectedIds != null) ...selectedIds};
    return all.where((p) {
      if (p.transportRecordId == transportId) return true;
      if (idSet.contains(p.id)) return true;
      if (p.serverRecordId != null && idSet.contains(p.serverRecordId)) return true;
      return false;
    }).toList();
  }

  /// Links selected purchase records to a transport record (status -> IN_TRANSIT)
  /// and unlinks any previously assigned purchases that were removed (status -> PENDING)
  Future<void> assignPurchasesToTransport(String transportId, List<String> purchaseIds, {bool notify = true}) async {
    final allPurchases = await getAllPurchases();
    final selectedSet = purchaseIds.toSet();

    for (final p in allPurchases) {
      final isSelected = selectedSet.contains(p.id) ||
          (p.serverRecordId != null && selectedSet.contains(p.serverRecordId));

      if (isSelected && (p.transportRecordId != transportId || p.status == 'PENDING')) {
        final updated = PurchaseRecord(
          id: p.id,
          serverRecordId: p.serverRecordId,
          familyCode: p.familyCode,
          farmerName: p.farmerName,
          village: p.village,
          variety: p.variety,
          grade: p.grade,
          standardPrice: p.standardPrice,
          additionalPrice: p.additionalPrice,
          finalPrice: p.finalPrice,
          sacks: p.sacks,
          sackWeights: p.sackWeights,
          totalWeight: p.totalWeight,
          totalPayment: p.totalPayment,
          seedBorrowed: p.seedBorrowed,
          seedRepayment: p.seedRepayment,
          seedDeduction: p.seedDeduction,
          additionalPremium: p.additionalPremium,
          netPayment: p.netPayment,
          signatureFarmer: p.signatureFarmer,
          signatureStaff: p.signatureStaff,
          specsRecordId: p.specsRecordId,
          transportRecordId: transportId,
          status: 'IN_TRANSIT',
          createdAt: p.createdAt,
          isSynced: p.isSynced,
          syncError: p.syncError,
        );
        await insertPurchase(updated, notify: false);
      } else if (!isSelected && p.transportRecordId == transportId) {
        final updated = PurchaseRecord(
          id: p.id,
          serverRecordId: p.serverRecordId,
          familyCode: p.familyCode,
          farmerName: p.farmerName,
          village: p.village,
          variety: p.variety,
          grade: p.grade,
          standardPrice: p.standardPrice,
          additionalPrice: p.additionalPrice,
          finalPrice: p.finalPrice,
          sacks: p.sacks,
          sackWeights: p.sackWeights,
          totalWeight: p.totalWeight,
          totalPayment: p.totalPayment,
          seedBorrowed: p.seedBorrowed,
          seedRepayment: p.seedRepayment,
          seedDeduction: p.seedDeduction,
          additionalPremium: p.additionalPremium,
          netPayment: p.netPayment,
          signatureFarmer: p.signatureFarmer,
          signatureStaff: p.signatureStaff,
          specsRecordId: p.specsRecordId,
          transportRecordId: null,
          status: 'PENDING',
          createdAt: p.createdAt,
          isSynced: p.isSynced,
          syncError: p.syncError,
        );
        await insertPurchase(updated, notify: false);
      }
    }
    if (notify) notifyDbChanged();
  }

  /// Unlinks all purchase records from a deleted transport record back to PENDING
  Future<void> unassignPurchasesFromTransport(String transportId, {bool notify = true}) async {
    await assignPurchasesToTransport(transportId, const [], notify: notify);
  }

  // --- Transport Records ---
  Future<void> insertTransport(TransportRecord record, {bool notify = true}) async {
    final safeMap = record.toMap();
    safeMap['truckPhotoUrl'] = sanitizeInlineMediaForSqlite(record.truckPhotoUrl);
    safeMap['driverSignature'] = sanitizeInlineMediaForSqlite(record.driverSignature);

    if (_useInMemory) {
      final sanitized = TransportRecord.fromMap(safeMap);
      _webTransports.removeWhere((e) => e.id == sanitized.id);
      _webTransports.add(sanitized);
      if (notify) notifyDbChanged();
      return;
    }
    final db = await instance.database;
    await db!.insert('transport_records', safeMap, conflictAlgorithm: ConflictAlgorithm.replace);
    if (notify) notifyDbChanged();
  }

  Future<List<TransportRecord>> getAllTransports() async {
    if (_useInMemory) {
      final copy = List<TransportRecord>.from(_webTransports);
      copy.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return copy;
    }
    final db = await instance.database;
    final result = await _queryRowsWithCursorFallback(
      db!,
      table: 'transport_records',
      safeColumnsWithoutBlob: const [
        'id',
        'serverRecordId',
        'driverName',
        'plateNumber',
        'mobileNumber',
        'truckCleaned',
        'loadingLocation',
        'destinationWarehouse',
        'notes',
        'totalSacks',
        'totalFieldWeight',
        'selectedPurchaseIdsJson',
        'status',
        'createdAt',
        'isSynced',
        'syncError',
      ],
    );
    return _mapRowsSafely(result, TransportRecord.fromMap, 'transport_records');
  }

  Future<void> deleteTransport(String id, {bool notify = true}) async {
    if (_useInMemory) {
      _webTransports.removeWhere((e) => e.id == id);
      if (notify) notifyDbChanged();
      return;
    }
    final db = await instance.database;
    await db!.delete('transport_records', where: 'id = ?', whereArgs: [id]);
    if (notify) notifyDbChanged();
  }

  // --- Sync Count ---
  Future<int> getUnsyncedCount() async {
    if (_useInMemory) {
      final s = _webSpecs.where((e) => !e.isSynced).length;
      final f = _webFarmers.where((e) => !e.isSynced).length;
      final p = _webPurchases.where((e) => !e.isSynced).length;
      final t = _webTransports.where((e) => !e.isSynced).length;
      return s + f + p + t;
    }
    final db = await instance.database;
    final s = Sqflite.firstIntValue(await db!.rawQuery('SELECT COUNT(*) FROM quality_specs WHERE isSynced = 0')) ?? 0;
    final f = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM farmer_profiles WHERE isSynced = 0')) ?? 0;
    final p = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM purchase_records WHERE isSynced = 0')) ?? 0;
    final t = Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM transport_records WHERE isSynced = 0')) ?? 0;
    return s + f + p + t;
  }

  /// Clear only synchronized records from local SQLite (frees up mobile device storage)
  Future<int> clearSyncedData() async {
    if (_useInMemory) {
      final s = _webSpecs.where((e) => e.isSynced).length;
      final f = _webFarmers.where((e) => e.isSynced).length;
      final p = _webPurchases.where((e) => e.isSynced).length;
      final t = _webTransports.where((e) => e.isSynced).length;
      _webSpecs.removeWhere((e) => e.isSynced);
      _webFarmers.removeWhere((e) => e.isSynced);
      _webPurchases.removeWhere((e) => e.isSynced);
      _webTransports.removeWhere((e) => e.isSynced);
      notifyDbChanged();
      return s + f + p + t;
    }
    final db = await instance.database;
    if (db != null) {
      final s = await db.delete('quality_specs', where: 'isSynced = 1');
      final f = await db.delete('farmer_profiles', where: 'isSynced = 1');
      final p = await db.delete('purchase_records', where: 'isSynced = 1');
      final t = await db.delete('transport_records', where: 'isSynced = 1');
      notifyDbChanged();
      return s + f + p + t;
    }
    return 0;
  }

  /// Wipe all local SQLite table data (for fresh app initialization / testing)
  Future<void> clearAllData() async {
    if (_useInMemory) {
      _webSpecs.clear();
      _webFarmers.clear();
      _webPurchases.clear();
      _webTransports.clear();
      notifyDbChanged();
      return;
    }
    final db = await instance.database;
    if (db != null) {
      await db.delete('quality_specs');
      await db.delete('farmer_profiles');
      await db.delete('purchase_records');
      await db.delete('transport_records');
      notifyDbChanged();
    }
  }
}
