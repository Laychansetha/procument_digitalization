import 'dart:convert';
import '../utils/safe_parse.dart';

class TransportRecord {
  final String id;
  final String? serverRecordId;
  final String driverName;
  final String plateNumber;
  final String? mobileNumber;
  final bool truckCleaned;
  final String? truckPhotoUrl;
  final String? driverSignature;
  final String loadingLocation;
  final String destinationWarehouse;
  final String? notes;
  final int totalSacks;
  final double totalFieldWeight;
  final List<String> selectedPurchaseIds;
  final String status;
  final DateTime createdAt;
  final bool isSynced;
  final String? syncError;

  TransportRecord({
    required this.id,
    this.serverRecordId,
    required this.driverName,
    required this.plateNumber,
    this.mobileNumber,
    this.truckCleaned = true,
    this.truckPhotoUrl,
    this.driverSignature,
    this.loadingLocation = 'Chhaeb Buying Station',
    this.destinationWarehouse = 'Central Mill Warehouse, Preah Vihear',
    this.notes,
    required this.totalSacks,
    required this.totalFieldWeight,
    required this.selectedPurchaseIds,
    this.status = 'EN_ROUTE',
    required this.createdAt,
    this.isSynced = false,
    this.syncError,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'serverRecordId': serverRecordId,
      'driverName': driverName,
      'plateNumber': plateNumber,
      'mobileNumber': mobileNumber,
      'truckCleaned': truckCleaned ? 1 : 0,
      'truckPhotoUrl': truckPhotoUrl,
      'driverSignature': driverSignature,
      'loadingLocation': loadingLocation,
      'destinationWarehouse': destinationWarehouse,
      'notes': notes,
      'totalSacks': totalSacks,
      'totalFieldWeight': totalFieldWeight,
      'selectedPurchaseIdsJson': jsonEncode(selectedPurchaseIds),
      'status': status,
      'createdAt': createdAt.toIso8601String(),
      'isSynced': isSynced ? 1 : 0,
      'syncError': syncError,
    };
  }

  factory TransportRecord.fromMap(Map<String, dynamic> map) {
    List<String> ids = [];
    if (map['selectedPurchaseIdsJson'] != null) {
      final decoded = SafeParse.tryJsonDecode(map['selectedPurchaseIdsJson']?.toString());
      if (decoded is List) {
        ids = decoded.map((e) => e.toString()).toList();
      }
    }

    return TransportRecord(
      id: map['id']?.toString() ?? '',
      serverRecordId: map['serverRecordId']?.toString(),
      driverName: map['driverName']?.toString() ?? '',
      plateNumber: map['plateNumber']?.toString() ?? '',
      mobileNumber: map['mobileNumber']?.toString(),
      truckCleaned: SafeParse.toBool(map['truckCleaned'], true),
      truckPhotoUrl: map['truckPhotoUrl']?.toString(),
      driverSignature: map['driverSignature']?.toString(),
      loadingLocation: map['loadingLocation']?.toString() ?? 'Chhaeb Buying Station',
      destinationWarehouse: map['destinationWarehouse']?.toString() ?? 'Central Mill Warehouse',
      notes: map['notes']?.toString(),
      totalSacks: SafeParse.toInt(map['totalSacks']),
      totalFieldWeight: SafeParse.toDouble(map['totalFieldWeight']),
      selectedPurchaseIds: ids,
      status: map['status']?.toString() ?? 'EN_ROUTE',
      createdAt: SafeParse.toDateTime(map['createdAt']),
      isSynced: SafeParse.toBool(map['isSynced']),
      syncError: map['syncError']?.toString(),
    );
  }

  Map<String, dynamic> toPostJson({String? uploadedPhotoUrl}) {
    return {
      'driverName': driverName,
      'plateNumber': plateNumber,
      'mobileNumber': mobileNumber ?? '',
      'truckCleaned': truckCleaned,
      'truckPhotoUrl': uploadedPhotoUrl ?? truckPhotoUrl ?? '',
      'driverSignature': driverSignature ?? '',
      'loadingLocation': loadingLocation,
      'destinationWarehouse': destinationWarehouse,
      'notes': notes ?? '',
      'selectedPurchaseIds': selectedPurchaseIds,
    };
  }
}
