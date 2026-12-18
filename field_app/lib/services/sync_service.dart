import 'dart:io';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import '../database/app_database.dart';
import '../database/config_dao.dart';
import '../models/specs_record.dart';
import '../models/farmer_profile.dart';
import '../models/purchase_record.dart';
import '../models/transport_record.dart';
import '../utils/safe_parse.dart';
import 'api_service.dart';
import 'auth_service.dart';

class SyncResult {
  final int syncedCount;
  final int errorCount;
  final String message;

  SyncResult({required this.syncedCount, required this.errorCount, required this.message});
}

class SharedDownloadResult {
  final int specsCount;
  final int farmersCount;
  final bool hasError;

  SharedDownloadResult({
    required this.specsCount,
    required this.farmersCount,
    this.hasError = false,
  });
}

class SyncService {
  static bool _isSyncRunning = false;
  static Future<SharedDownloadResult>? _inFlightSharedDownload;

  /// Maximum raw image file size eligible for inline Base64 fallback if `/api/upload` fails.
  /// Keeps payload & RAM spikes strictly bounded on low-memory rural Android devices.
  static const int _maxInlineFallbackBytes = 1024 * 1024; // 1 MB

  /// Threshold above which JSON decoding is offloaded to a background isolate via `compute()`.
  static const int _isolateDecodeThresholdChars = 50000;

  final ApiService _apiService;

  SyncService({ApiService? apiService}) : _apiService = apiService ?? ApiService();

  String _extractErrorMessage(String body, int statusCode) {
    final decoded = SafeParse.tryJsonDecode(body);
    if (decoded is Map && decoded['error'] != null) {
      return decoded['error'].toString();
    }
    return 'Server returned HTTP $statusCode';
  }

  Future<dynamic> _decodeResponseJson(String body) async {
    if (body.isEmpty) return null;
    if (body.length > _isolateDecodeThresholdChars) {
      try {
        return await compute(decodeJsonSafelyInIsolate, body);
      } catch (_) {
        return SafeParse.tryJsonDecode(body);
      }
    }
    return SafeParse.tryJsonDecode(body);
  }

  /// Prepares an image URL/payload for POST without causing OOM or saving raw Base64 to SQLite.
  /// Returns a record of `(payloadUrl, persistableUrl)` where `persistableUrl` is safe for SQLite.
  Future<({String? payloadUrl, String? uploadedUrl})> _preparePhotoForSync(String? currentUrl) async {
    if (currentUrl == null || currentUrl.isEmpty) {
      return (payloadUrl: null, uploadedUrl: null);
    }

    if (currentUrl.startsWith('/uploads/') ||
        currentUrl.startsWith('http://') ||
        currentUrl.startsWith('https://')) {
      return (payloadUrl: currentUrl, uploadedUrl: currentUrl);
    }

    if (currentUrl.startsWith('data:image/')) {
      return (payloadUrl: currentUrl, uploadedUrl: null);
    }

    if (!kIsWeb) {
      try {
        final file = File(currentUrl);
        if (await file.exists()) {
          final uploaded = await _apiService.uploadPhoto(file);
          if (uploaded != null && uploaded.isNotEmpty) {
            return (payloadUrl: uploaded, uploadedUrl: uploaded);
          }

          // Fallback to inline Base64 ONLY when the file is small enough to stay safe in RAM
          final fileLength = await file.length();
          if (fileLength > 0 && fileLength <= _maxInlineFallbackBytes) {
            final bytes = await file.readAsBytes();
            final inlineDataUri = 'data:image/jpeg;base64,${base64Encode(bytes)}';
            return (payloadUrl: inlineDataUri, uploadedUrl: null);
          } else {
            debugPrint('⚠️ Photo upload failed and file ($fileLength bytes) is too large for inline Base64 fallback; keeping local file path for retry.');
          }
        }
      } catch (e) {
        debugPrint('Error preparing photo for upload: $e');
      }
    }

    return (payloadUrl: null, uploadedUrl: null);
  }

  /// Picks the cleanest compact URL to store back into SQLite after server POST/PUT succeeds.
  /// ALWAYS prefers the server's compact `/uploads/...` URL over raw Base64 blobs.
  String? _resolvePersistedMediaUrl({
    required dynamic serverReturnedUrl,
    required String? uploadedUrl,
    required String? previousLocalUrl,
  }) {
    final serverStr = serverReturnedUrl?.toString().trim();
    if (serverStr != null &&
        serverStr.isNotEmpty &&
        !serverStr.startsWith('data:')) {
      return serverStr;
    }
    if (uploadedUrl != null &&
        uploadedUrl.isNotEmpty &&
        !uploadedUrl.startsWith('data:')) {
      return uploadedUrl;
    }
    return AppDatabase.sanitizeInlineMediaForSqlite(previousLocalUrl);
  }

  /// Execute sequential background/manual sync with central PostgreSQL server
  Future<SyncResult> syncAllOfflineRecords({Function(String status)? onProgress}) async {
    if (_isSyncRunning) {
      return SyncResult(
        syncedCount: 0,
        errorCount: 0,
        message: 'Synchronization is already in progress...',
      );
    }

    _isSyncRunning = true;
    int syncedCount = 0;
    int errorCount = 0;
    String? lastErrorMsg;
    bool didModifyDb = false;

    try {
      // Wait for any already-running background shared download to settle cleanly first
      if (_inFlightSharedDownload != null) {
        try {
          await _inFlightSharedDownload;
        } catch (_) {}
      }

      final db = AppDatabase.instance;
      final userInfo = await AuthService.getUserInfo();
      final staffName = userInfo['name'] ?? 'Field Inspector';

      // 1. SYNC SPECS RECORDS
      final specsList = await db.getAllSpecs();
      final unsyncedSpecs = specsList.where((s) => !s.isSynced).toList();

      for (var spec in unsyncedSpecs) {
        if (onProgress != null) onProgress('Syncing Specs for ${spec.familyCode} (${spec.village})...');
        try {
          final res = await _apiService.postData('/api/specs', spec.toPostJson());
          if (res.statusCode == 200 || res.statusCode == 201) {
            final data = await _decodeResponseJson(res.body);
            final serverId = data is Map ? data['id']?.toString() : null;
            if (serverId != null && serverId.isNotEmpty) {
              for (final other in specsList) {
                if (other.id != spec.id && (other.id == serverId || other.serverRecordId == serverId)) {
                  await db.deleteSpecs(other.id, notify: false);
                }
              }
            }
            final updated = SpecsRecord(
              id: spec.id,
              serverRecordId: serverId ?? spec.serverRecordId,
              familyCode: spec.familyCode,
              farmerName: spec.farmerName,
              village: spec.village,
              paddyType: spec.paddyType,
              selectedGrade: spec.selectedGrade,
              isOrganic: spec.isOrganic,
              moisture: spec.moisture,
              foreignMatter: spec.foreignMatter,
              wholeGrain: spec.wholeGrain,
              brokenRice: spec.brokenRice,
              impurity: spec.impurity,
              isValid: spec.isValid,
              basePrice: spec.basePrice,
              organicBonus: spec.organicBonus,
              finalPrice: spec.finalPrice,
              createdAt: spec.createdAt,
              isSynced: true,
              syncError: null,
            );
            await db.insertSpecs(updated, notify: false);
            didModifyDb = true;
            syncedCount++;
          } else {
            errorCount++;
            lastErrorMsg = _extractErrorMessage(res.body, res.statusCode);
            final failed = SpecsRecord(
              id: spec.id,
              serverRecordId: spec.serverRecordId,
              familyCode: spec.familyCode,
              farmerName: spec.farmerName,
              village: spec.village,
              paddyType: spec.paddyType,
              selectedGrade: spec.selectedGrade,
              isOrganic: spec.isOrganic,
              moisture: spec.moisture,
              foreignMatter: spec.foreignMatter,
              wholeGrain: spec.wholeGrain,
              brokenRice: spec.brokenRice,
              impurity: spec.impurity,
              isValid: spec.isValid,
              basePrice: spec.basePrice,
              organicBonus: spec.organicBonus,
              finalPrice: spec.finalPrice,
              createdAt: spec.createdAt,
              isSynced: false,
              syncError: lastErrorMsg,
            );
            await db.insertSpecs(failed, notify: false);
            didModifyDb = true;
          }
        } catch (e) {
          errorCount++;
          lastErrorMsg = 'Connection error: $e';
        }
      }

      // 2. SYNC FARMER PAYMENT PROFILES
      final farmersList = await db.getAllFarmers();
      final unsyncedFarmers = farmersList.where((f) => !f.isSynced).toList();

      for (var farmer in unsyncedFarmers) {
        if (onProgress != null) onProgress('Syncing Farmer Profile for ${farmer.familyCode} (${farmer.village})...');
        try {
          final photoPrep = await _preparePhotoForSync(farmer.bankDocumentUrl);

          final res = await _apiService.postData(
            '/api/farmers',
            farmer.toPostJson(uploadedPhotoUrl: photoPrep.payloadUrl),
          );

          if (res.statusCode == 200 || res.statusCode == 201) {
            final data = await _decodeResponseJson(res.body);
            final serverId = data is Map ? data['id']?.toString() : null;
            final serverDocUrl = data is Map ? data['bankDocumentUrl'] : null;

            if (serverId != null && serverId.isNotEmpty) {
              for (final other in farmersList) {
                if (other.id != farmer.id && (other.id == serverId || other.serverRecordId == serverId)) {
                  await db.deleteFarmer(other.id, notify: false);
                }
              }
            }

            final persistedDocUrl = _resolvePersistedMediaUrl(
              serverReturnedUrl: serverDocUrl,
              uploadedUrl: photoPrep.uploadedUrl,
              previousLocalUrl: farmer.bankDocumentUrl,
            );

            final updated = FarmerProfile(
              id: farmer.id,
              serverRecordId: serverId ?? farmer.serverRecordId,
              familyCode: farmer.familyCode,
              farmerName: farmer.farmerName,
              village: farmer.village,
              phone: farmer.phone,
              paymentMethod: farmer.paymentMethod,
              bankName: farmer.bankName,
              accountNumber: farmer.accountNumber,
              accountHolder: farmer.accountHolder,
              relationship: farmer.relationship,
              bankDocumentUrl: persistedDocUrl,
              createdAt: farmer.createdAt,
              isSynced: true,
              syncError: null,
            );
            await db.insertFarmer(updated, notify: false);
            didModifyDb = true;
            syncedCount++;
          } else {
            errorCount++;
            lastErrorMsg = _extractErrorMessage(res.body, res.statusCode);
            final failed = FarmerProfile(
              id: farmer.id,
              serverRecordId: farmer.serverRecordId,
              familyCode: farmer.familyCode,
              farmerName: farmer.farmerName,
              village: farmer.village,
              phone: farmer.phone,
              paymentMethod: farmer.paymentMethod,
              bankName: farmer.bankName,
              accountNumber: farmer.accountNumber,
              accountHolder: farmer.accountHolder,
              relationship: farmer.relationship,
              bankDocumentUrl: farmer.bankDocumentUrl,
              createdAt: farmer.createdAt,
              isSynced: false,
              syncError: lastErrorMsg,
            );
            await db.insertFarmer(failed, notify: false);
            didModifyDb = true;
          }
        } catch (e) {
          errorCount++;
          lastErrorMsg = 'Connection error: $e';
        }
      }

      // 3. SYNC PURCHASE INVOICES
      final allSpecs = await db.getAllSpecs();
      final specsServerMap = <String, String>{};
      for (var s in allSpecs) {
        if (s.serverRecordId != null && s.serverRecordId!.isNotEmpty) {
          specsServerMap[s.id] = s.serverRecordId!;
        }
      }

      final purchasesList = await db.getAllPurchases();
      final unsyncedPurchases = purchasesList.where((p) => !p.isSynced).toList();

      for (var purchase in unsyncedPurchases) {
        if (onProgress != null) onProgress('Syncing Purchase Invoice for ${purchase.familyCode} (${purchase.village})...');
        try {
          final payload = purchase.toPostJson();
          if (purchase.specsRecordId != null && specsServerMap.containsKey(purchase.specsRecordId)) {
            payload['specsRecordId'] = specsServerMap[purchase.specsRecordId];
          }

          final isUpdate = purchase.serverRecordId != null && purchase.serverRecordId!.isNotEmpty;
          final res = isUpdate
              ? await _apiService.putData('/api/purchases/${purchase.serverRecordId}', payload)
              : await _apiService.postData('/api/purchases', payload);
          if (res.statusCode == 200 || res.statusCode == 201) {
            final data = await _decodeResponseJson(res.body);
            final serverId = (data is Map ? data['id']?.toString() : null) ?? purchase.serverRecordId;
            final serverFarmerSig = data is Map ? data['signatureFarmer'] : null;
            final persistedFarmerSig = _resolvePersistedMediaUrl(
              serverReturnedUrl: serverFarmerSig,
              uploadedUrl: null,
              previousLocalUrl: purchase.signatureFarmer,
            );

            final updated = PurchaseRecord(
              id: purchase.id,
              serverRecordId: serverId,
              familyCode: purchase.familyCode,
              farmerName: purchase.farmerName,
              village: purchase.village,
              variety: purchase.variety,
              grade: purchase.grade,
              standardPrice: purchase.standardPrice,
              additionalPrice: purchase.additionalPrice,
              finalPrice: purchase.finalPrice,
              sacks: purchase.sacks,
              sackWeights: purchase.sackWeights,
              totalWeight: purchase.totalWeight,
              totalPayment: purchase.totalPayment,
              seedBorrowed: purchase.seedBorrowed,
              seedRepayment: purchase.seedRepayment,
              seedDeduction: purchase.seedDeduction,
              additionalPremium: purchase.additionalPremium,
              netPayment: purchase.netPayment,
              signatureFarmer: persistedFarmerSig,
              signatureStaff: purchase.signatureStaff,
              specsRecordId: payload['specsRecordId']?.toString() ?? purchase.specsRecordId,
              transportRecordId: purchase.transportRecordId,
              status: purchase.status,
              createdAt: purchase.createdAt,
              isSynced: true,
              syncError: null,
            );
            await db.insertPurchase(updated, notify: false);
            didModifyDb = true;
            syncedCount++;
          } else {
            errorCount++;
            lastErrorMsg = _extractErrorMessage(res.body, res.statusCode);
            final failed = PurchaseRecord(
              id: purchase.id,
              serverRecordId: purchase.serverRecordId,
              familyCode: purchase.familyCode,
              farmerName: purchase.farmerName,
              village: purchase.village,
              variety: purchase.variety,
              grade: purchase.grade,
              standardPrice: purchase.standardPrice,
              additionalPrice: purchase.additionalPrice,
              finalPrice: purchase.finalPrice,
              sacks: purchase.sacks,
              sackWeights: purchase.sackWeights,
              totalWeight: purchase.totalWeight,
              totalPayment: purchase.totalPayment,
              seedBorrowed: purchase.seedBorrowed,
              seedRepayment: purchase.seedRepayment,
              seedDeduction: purchase.seedDeduction,
              additionalPremium: purchase.additionalPremium,
              netPayment: purchase.netPayment,
              signatureFarmer: purchase.signatureFarmer,
              signatureStaff: purchase.signatureStaff,
              specsRecordId: purchase.specsRecordId,
              transportRecordId: purchase.transportRecordId,
              status: purchase.status,
              createdAt: purchase.createdAt,
              isSynced: false,
              syncError: lastErrorMsg,
            );
            await db.insertPurchase(failed, notify: false);
            didModifyDb = true;
          }
        } catch (e) {
          errorCount++;
          lastErrorMsg = 'Connection error: $e';
        }
      }

      // 4. SYNC TRANSPORT DISPATCHES
      final updatedPurchases = await db.getAllPurchases();
      final purchaseServerMap = <String, String>{};
      for (var p in updatedPurchases) {
        if (p.serverRecordId != null && p.serverRecordId!.isNotEmpty) {
          purchaseServerMap[p.id] = p.serverRecordId!;
          purchaseServerMap[p.serverRecordId!] = p.serverRecordId!;
        } else {
          purchaseServerMap[p.id] = p.id;
        }
      }

      final transportList = await db.getAllTransports();
      final unsyncedTransport = transportList.where((t) => !t.isSynced).toList();

      for (var transport in unsyncedTransport) {
        if (onProgress != null) onProgress('Syncing Transport Dispatch for ${transport.plateNumber}...');
        try {
          final photoPrep = await _preparePhotoForSync(transport.truckPhotoUrl);

          final payload = transport.toPostJson(uploadedPhotoUrl: photoPrep.payloadUrl);
          final resolvedIds = transport.selectedPurchaseIds.map((id) => purchaseServerMap[id] ?? id).toList();
          payload['selectedPurchaseIds'] = resolvedIds;
          payload['destinationWarehouse'] = ConfigDao.getWarehouseId(transport.destinationWarehouse);
          payload['fieldStaffName'] = staffName;

          final isUpdate = transport.serverRecordId != null && transport.serverRecordId!.isNotEmpty;
          final res = isUpdate
              ? await _apiService.putData('/api/transport/${transport.serverRecordId}', payload)
              : await _apiService.postData('/api/transport', payload);
          if (res.statusCode == 200 || res.statusCode == 201) {
            final data = await _decodeResponseJson(res.body);
            final serverTransportId = (data is Map ? data['id']?.toString() : null) ?? transport.serverRecordId;
            final serverPlate = (data is Map ? data['plateNumber']?.toString() : null) ?? transport.plateNumber;
            final serverPhotoUrl = data is Map ? data['truckPhotoUrl'] : null;
            final serverDriverSig = data is Map ? data['driverSignature'] : null;

            final persistedPhotoUrl = _resolvePersistedMediaUrl(
              serverReturnedUrl: serverPhotoUrl,
              uploadedUrl: photoPrep.uploadedUrl,
              previousLocalUrl: transport.truckPhotoUrl,
            );
            final persistedDriverSig = _resolvePersistedMediaUrl(
              serverReturnedUrl: serverDriverSig,
              uploadedUrl: null,
              previousLocalUrl: transport.driverSignature,
            );

            final newLocalId = (serverTransportId != null && serverTransportId.isNotEmpty)
                ? serverTransportId
                : transport.id;
            final updated = TransportRecord(
              id: newLocalId,
              serverRecordId: serverTransportId,
              driverName: transport.driverName,
              plateNumber: serverPlate,
              mobileNumber: transport.mobileNumber,
              truckCleaned: transport.truckCleaned,
              truckPhotoUrl: persistedPhotoUrl,
              driverSignature: persistedDriverSig,
              loadingLocation: transport.loadingLocation,
              destinationWarehouse: ConfigDao.getWarehouseId(transport.destinationWarehouse),
              notes: transport.notes,
              totalSacks: transport.totalSacks,
              totalFieldWeight: transport.totalFieldWeight,
              selectedPurchaseIds: resolvedIds,
              status: transport.status,
              createdAt: transport.createdAt,
              isSynced: true,
              syncError: null,
            );
            if (newLocalId != transport.id) {
              await db.unassignPurchasesFromTransport(transport.id, notify: false);
              await db.deleteTransport(transport.id, notify: false);
            }
            await db.insertTransport(updated, notify: false);
            await db.assignPurchasesToTransport(newLocalId, resolvedIds, notify: false);
            didModifyDb = true;
            syncedCount++;
          } else {
            errorCount++;
            lastErrorMsg = _extractErrorMessage(res.body, res.statusCode);
            final failed = TransportRecord(
              id: transport.id,
              serverRecordId: transport.serverRecordId,
              driverName: transport.driverName,
              plateNumber: transport.plateNumber,
              mobileNumber: transport.mobileNumber,
              truckCleaned: transport.truckCleaned,
              truckPhotoUrl: transport.truckPhotoUrl,
              driverSignature: transport.driverSignature,
              loadingLocation: transport.loadingLocation,
              destinationWarehouse: ConfigDao.getWarehouseId(transport.destinationWarehouse),
              notes: transport.notes,
              totalSacks: transport.totalSacks,
              totalFieldWeight: transport.totalFieldWeight,
              selectedPurchaseIds: transport.selectedPurchaseIds,
              status: transport.status,
              createdAt: transport.createdAt,
              isSynced: false,
              syncError: lastErrorMsg,
            );
            await db.insertTransport(failed, notify: false);
            didModifyDb = true;
          }
        } catch (e) {
          errorCount++;
          lastErrorMsg = 'Connection error: $e';
        }
      }

      // 5. RECONCILE SERVER STATUS FOR EXISTING SYNCED RECORDS
      final reconciled = await _reconcileSyncedStatuses();
      if (reconciled) didModifyDb = true;

      // 6. DOWNLOAD SHARED SITE SPECS & FARMER PROFILES (FIELD TEAM ONLY)
      final sharedResult = await _downloadSharedFieldRecordsInternal(
        onProgress: onProgress,
        notify: false,
      );
      final downloadedTotal = sharedResult.specsCount + sharedResult.farmersCount;
      if (downloadedTotal > 0) didModifyDb = true;

      String message;
      if (errorCount > 0) {
        message = 'Sync completed with $errorCount warning(s)${lastErrorMsg != null ? ': $lastErrorMsg' : '.'}';
      } else if (syncedCount > 0 && downloadedTotal > 0) {
        message = 'Synced $syncedCount record(s) & updated $downloadedTotal shared site record(s).';
      } else if (syncedCount > 0) {
        message = 'Successfully synchronized $syncedCount record(s) with central PostgreSQL server.';
      } else if (downloadedTotal > 0) {
        message = 'Downloaded $downloadedTotal shared site record(s) (${sharedResult.specsCount} Specs, ${sharedResult.farmersCount} Farmers).';
      } else {
        message = 'All records are up to date!';
      }

      return SyncResult(
        syncedCount: syncedCount,
        errorCount: errorCount,
        message: message,
      );
    } finally {
      _isSyncRunning = false;
      if (didModifyDb) {
        AppDatabase.instance.notifyDbChanged();
      }
    }
  }

  /// Reconciles statuses of local synced Purchase and Transport records against the server
  /// so Warehouse Receiving / Rejection status updates are reflected on the tablet.
  Future<bool> _reconcileSyncedStatuses() async {
    bool didModify = false;
    try {
      final db = AppDatabase.instance;
      final localPurchases = await db.getAllPurchases();
      final localTransports = await db.getAllTransports();

      if (localPurchases.any((p) => p.isSynced)) {
        try {
          final resP = await _apiService.getData('/api/purchases');
          if (resP.statusCode == 200) {
            final remoteList = await _decodeResponseJson(resP.body);
            if (remoteList is List) {
              final remoteMap = <String, Map<String, dynamic>>{};
              for (final item in remoteList) {
                if (item is Map && item['id'] != null) {
                  remoteMap[item['id'].toString()] = Map<String, dynamic>.from(item);
                }
              }
              for (final lp in localPurchases.where((p) => p.isSynced)) {
                final lookupId = lp.serverRecordId ?? lp.id;
                final remote = remoteMap[lookupId];
                if (remote != null) {
                  final remoteStatus = remote['status']?.toString() ?? lp.status;
                  final remoteTransportId = remote['transportRecordId']?.toString() ?? lp.transportRecordId;
                  if (remoteStatus != lp.status || remoteTransportId != lp.transportRecordId) {
                    await db.insertPurchase(
                      PurchaseRecord(
                        id: lp.id,
                        serverRecordId: lp.serverRecordId ?? lookupId,
                        familyCode: lp.familyCode,
                        farmerName: lp.farmerName,
                        village: lp.village,
                        variety: lp.variety,
                        grade: lp.grade,
                        standardPrice: lp.standardPrice,
                        additionalPrice: lp.additionalPrice,
                        finalPrice: lp.finalPrice,
                        sacks: lp.sacks,
                        sackWeights: lp.sackWeights,
                        totalWeight: lp.totalWeight,
                        totalPayment: lp.totalPayment,
                        seedBorrowed: lp.seedBorrowed,
                        seedRepayment: lp.seedRepayment,
                        seedDeduction: lp.seedDeduction,
                        additionalPremium: lp.additionalPremium,
                        netPayment: lp.netPayment,
                        signatureFarmer: lp.signatureFarmer,
                        signatureStaff: lp.signatureStaff,
                        specsRecordId: lp.specsRecordId,
                        transportRecordId: remoteTransportId,
                        status: remoteStatus,
                        createdAt: lp.createdAt,
                        isSynced: true,
                        syncError: null,
                      ),
                      notify: false,
                    );
                    didModify = true;
                  }
                }
              }
            }
          }
        } catch (e) {
          debugPrint('Purchase status reconciliation skipped/offline: $e');
        }
      }

      if (localTransports.any((t) => t.isSynced)) {
        try {
          final resT = await _apiService.getData('/api/transport');
          if (resT.statusCode == 200) {
            final remoteList = await _decodeResponseJson(resT.body);
            if (remoteList is List) {
              final remoteMap = <String, Map<String, dynamic>>{};
              for (final item in remoteList) {
                if (item is Map && item['id'] != null) {
                  remoteMap[item['id'].toString()] = Map<String, dynamic>.from(item);
                }
              }
              final refreshedPurchases = await db.getAllPurchases();
              for (final lt in localTransports.where((t) => t.isSynced)) {
                final lookupId = lt.serverRecordId ?? lt.id;
                Map<String, dynamic>? remote = remoteMap[lookupId];

                // If the server renamed TransportRecord.id after a plate edit, match via linked purchase
                if (remote == null) {
                  for (final pid in lt.selectedPurchaseIds) {
                    final linked = refreshedPurchases.where((p) => p.id == pid || p.serverRecordId == pid);
                    for (final lp in linked) {
                      final candidateTid = lp.transportRecordId;
                      if (candidateTid != null && remoteMap.containsKey(candidateTid)) {
                        remote = remoteMap[candidateTid];
                        break;
                      }
                    }
                    if (remote != null) break;
                  }
                }

                if (remote != null) {
                  final remoteId = remote['id']?.toString() ?? lookupId;
                  final remoteStatus = remote['status']?.toString() ?? lt.status;
                  final remotePlate = remote['plateNumber']?.toString() ?? lt.plateNumber;
                  if (remoteId != lt.id ||
                      remoteId != lt.serverRecordId ||
                      remoteStatus != lt.status ||
                      remotePlate != lt.plateNumber) {
                    if (remoteId != lt.id) {
                      await db.deleteTransport(lt.id, notify: false);
                    }
                    await db.insertTransport(
                      TransportRecord(
                        id: remoteId,
                        serverRecordId: remoteId,
                        driverName: lt.driverName,
                        plateNumber: remotePlate,
                        mobileNumber: lt.mobileNumber,
                        truckCleaned: lt.truckCleaned,
                        truckPhotoUrl: lt.truckPhotoUrl,
                        driverSignature: lt.driverSignature,
                        loadingLocation: lt.loadingLocation,
                        destinationWarehouse: lt.destinationWarehouse,
                        notes: lt.notes,
                        totalSacks: lt.totalSacks,
                        totalFieldWeight: lt.totalFieldWeight,
                        selectedPurchaseIds: lt.selectedPurchaseIds,
                        status: remoteStatus,
                        createdAt: lt.createdAt,
                        isSynced: true,
                        syncError: null,
                      ),
                      notify: false,
                    );
                    didModify = true;
                  }
                }
              }
            }
          }
        } catch (e) {
          debugPrint('Transport status reconciliation skipped/offline: $e');
        }
      }
    } catch (e) {
      debugPrint('Status reconciliation skipped/offline: $e');
    }
    return didModify;
  }

  /// Downloads all Specs Records and Farmer Payment Information for the Field Team user's
  /// assigned site/provinces and merges them into local SQLite without duplicating records
  /// or overwriting unsynced local edits. Restricted strictly to Field Team (FIELD) accounts.
  ///
  /// Deduplicated across concurrent callers to prevent parallel download & SQLite storms.
  Future<SharedDownloadResult> downloadSharedFieldRecords({Function(String status)? onProgress}) async {
    if (_inFlightSharedDownload != null) {
      return _inFlightSharedDownload!;
    }
    if (_isSyncRunning) {
      return SharedDownloadResult(specsCount: 0, farmersCount: 0);
    }

    final future = _downloadSharedFieldRecordsInternal(
      onProgress: onProgress,
      notify: true,
    );
    _inFlightSharedDownload = future;
    try {
      return await future;
    } finally {
      if (identical(_inFlightSharedDownload, future)) {
        _inFlightSharedDownload = null;
      }
    }
  }

  Future<SharedDownloadResult> _downloadSharedFieldRecordsInternal({
    Function(String status)? onProgress,
    required bool notify,
  }) async {
    try {
      final userInfo = await AuthService.getUserInfo();
      final userRole = (userInfo['role'] ?? 'FIELD').toUpperCase();
      if (userRole != 'FIELD') {
        return SharedDownloadResult(specsCount: 0, farmersCount: 0);
      }

      final db = AppDatabase.instance;
      final userProvinces = await AuthService.getAssignedProvinceList();
      final allowedVillages = ConfigDao.instance.getVillagesForProvinces(userProvinces);
      final isUnrestricted = userProvinces.isEmpty ||
          userProvinces.length >= 4 ||
          userProvinces.any((p) => p.toLowerCase().trim() == 'all' || p.toLowerCase().trim() == 'na');
      final restrictByVillage = !isUnrestricted && allowedVillages.isNotEmpty;

      int specsCount = 0;
      int farmersCount = 0;
      bool hasError = false;
      bool didUpsert = false;

      // 1. Download & merge shared Specs Records
      if (onProgress != null) onProgress('Downloading shared site Specs Records...');
      try {
        final resSpecs = await _apiService.getData('/api/specs');
        if (resSpecs.statusCode == 200) {
          final remoteList = await _decodeResponseJson(resSpecs.body);
          if (remoteList is List) {
            final localSpecs = await db.getAllSpecs();
            final byServerId = <String, SpecsRecord>{};
            final byId = <String, SpecsRecord>{};
            final byComposite = <String, SpecsRecord>{};

            for (final s in localSpecs) {
              byId[s.id] = s;
              if (s.serverRecordId != null && s.serverRecordId!.isNotEmpty) {
                byServerId[s.serverRecordId!] = s;
              }
              final key =
                  '${s.familyCode.toUpperCase().trim()}|${s.village.trim()}|${s.paddyType.trim()}|${s.selectedGrade.trim()}';
              byComposite[key] = s;
            }

            final toUpsert = <SpecsRecord>[];
            for (final raw in remoteList) {
              if (raw is! Map) continue;
              final item = Map<String, dynamic>.from(raw);
              final remoteId = item['id']?.toString();
              if (remoteId == null || remoteId.isEmpty) continue;

              final familyCode = (item['familyCode']?.toString() ?? '').toUpperCase().trim();
              final farmerName = (item['farmerName']?.toString() ?? '').trim();
              final village = (item['village']?.toString() ?? '').trim();
              final paddyType = (item['paddyType']?.toString() ?? '').trim();
              final selectedGrade = (item['selectedGrade']?.toString() ?? '').trim();

              if (familyCode.isEmpty || paddyType.isEmpty || selectedGrade.isEmpty) continue;
              if (restrictByVillage && !allowedVillages.contains(village)) continue;

              final compositeKey = '$familyCode|$village|$paddyType|$selectedGrade';
              final localMatch = byServerId[remoteId] ?? byId[remoteId] ?? byComposite[compositeKey];

              // Never overwrite unsynced local offline creations/edits
              if (localMatch != null && !localMatch.isSynced) {
                continue;
              }

              final merged = SpecsRecord(
                id: localMatch?.id ?? remoteId,
                serverRecordId: remoteId,
                familyCode: familyCode,
                farmerName: farmerName,
                village: village,
                paddyType: paddyType,
                selectedGrade: selectedGrade,
                isOrganic: SafeParse.toBool(item['isOrganic'], true),
                moisture: SafeParse.toDouble(item['moisture']),
                foreignMatter: SafeParse.toDouble(item['foreignMatter']),
                wholeGrain: SafeParse.toNullableDouble(item['wholeGrain']),
                brokenRice: SafeParse.toNullableDouble(item['brokenRice']),
                impurity: SafeParse.toNullableDouble(item['impurity']),
                isValid: SafeParse.toBool(item['isValid'], true),
                basePrice: SafeParse.toDouble(item['basePrice']),
                organicBonus: 0.0,
                finalPrice: SafeParse.toDouble(item['finalPrice']),
                createdAt: SafeParse.toDateTime(item['createdAt']),
                isSynced: true,
                syncError: null,
              );

              toUpsert.add(merged);
              specsCount++;
            }

            if (toUpsert.isNotEmpty) {
              await db.upsertSpecsBatch(toUpsert, notify: false);
              didUpsert = true;
            }
          } else {
            hasError = true;
          }
        } else {
          hasError = true;
        }
      } catch (e) {
        hasError = true;
        debugPrint('Shared Specs download skipped/offline: $e');
      }

      // 2. Download & merge shared Farmer Payment Information
      if (onProgress != null) onProgress('Downloading shared site Farmer Profiles...');
      try {
        final resFarmers = await _apiService.getData('/api/farmers');
        if (resFarmers.statusCode == 200) {
          final remoteList = await _decodeResponseJson(resFarmers.body);
          if (remoteList is List) {
            final localFarmers = await db.getAllFarmers();
            final byServerId = <String, FarmerProfile>{};
            final byId = <String, FarmerProfile>{};
            final byComposite = <String, FarmerProfile>{};

            for (final f in localFarmers) {
              byId[f.id] = f;
              if (f.serverRecordId != null && f.serverRecordId!.isNotEmpty) {
                byServerId[f.serverRecordId!] = f;
              }
              final key = '${f.familyCode.toUpperCase().trim()}|${f.village.trim()}';
              byComposite[key] = f;
            }

            final toUpsert = <FarmerProfile>[];
            for (final raw in remoteList) {
              if (raw is! Map) continue;
              final item = Map<String, dynamic>.from(raw);
              final remoteId = item['id']?.toString();
              if (remoteId == null || remoteId.isEmpty) continue;

              final familyCode = (item['familyCode']?.toString() ?? '').toUpperCase().trim();
              final farmerName = (item['farmerName']?.toString() ?? '').trim();
              final village = (item['village']?.toString() ?? '').trim();

              if (familyCode.isEmpty || farmerName.isEmpty) continue;
              if (restrictByVillage && !allowedVillages.contains(village)) continue;

              final compositeKey = '$familyCode|$village';
              final localMatch = byServerId[remoteId] ?? byId[remoteId] ?? byComposite[compositeKey];

              // Never overwrite unsynced local offline creations/edits
              if (localMatch != null && !localMatch.isSynced) {
                continue;
              }

              final remoteDocUrl = AppDatabase.sanitizeInlineMediaForSqlite(
                item['bankDocumentUrl']?.toString(),
              );
              final merged = FarmerProfile(
                id: localMatch?.id ?? remoteId,
                serverRecordId: remoteId,
                familyCode: familyCode,
                farmerName: farmerName,
                village: village,
                phone: item['phone']?.toString(),
                paymentMethod: item['paymentMethod']?.toString() ?? 'Bank Transfer',
                bankName: item['bankName']?.toString(),
                accountNumber: item['accountNumber']?.toString(),
                accountHolder: item['accountHolder']?.toString(),
                relationship: item['relationship']?.toString() ?? 'Self',
                bankDocumentUrl: (remoteDocUrl != null && remoteDocUrl.isNotEmpty)
                    ? remoteDocUrl
                    : localMatch?.bankDocumentUrl,
                createdAt: SafeParse.toDateTime(item['createdAt']),
                isSynced: true,
                syncError: null,
              );

              toUpsert.add(merged);
              farmersCount++;
            }

            if (toUpsert.isNotEmpty) {
              await db.upsertFarmersBatch(toUpsert, notify: false);
              didUpsert = true;
            }
          } else {
            hasError = true;
          }
        } else {
          hasError = true;
        }
      } catch (e) {
        hasError = true;
        debugPrint('Shared Farmers download skipped/offline: $e');
      }

      if (notify && didUpsert) {
        db.notifyDbChanged();
      }

      return SharedDownloadResult(
        specsCount: specsCount,
        farmersCount: farmersCount,
        hasError: hasError,
      );
    } catch (e) {
      debugPrint('downloadSharedFieldRecords error: $e');
      return SharedDownloadResult(specsCount: 0, farmersCount: 0, hasError: true);
    }
  }
}
