import '../utils/safe_parse.dart';

class FarmerProfile {
  final String id;
  final String? serverRecordId;
  final String familyCode;
  final String farmerName;
  final String village;
  final String? phone;
  final String paymentMethod;
  final String? bankName;
  final String? accountNumber;
  final String? accountHolder;
  final String relationship;
  final String? bankDocumentUrl; // Local image file path or HTTP URL
  final DateTime createdAt;
  final bool isSynced;
  final String? syncError;

  FarmerProfile({
    required this.id,
    this.serverRecordId,
    required this.familyCode,
    required this.farmerName,
    required this.village,
    this.phone,
    this.paymentMethod = 'Bank Transfer',
    this.bankName,
    this.accountNumber,
    this.accountHolder,
    this.relationship = 'Self',
    this.bankDocumentUrl,
    required this.createdAt,
    this.isSynced = false,
    this.syncError,
  });

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'serverRecordId': serverRecordId,
      'familyCode': familyCode,
      'farmerName': farmerName,
      'village': village,
      'phone': phone,
      'paymentMethod': paymentMethod,
      'bankName': bankName,
      'accountNumber': accountNumber,
      'accountHolder': accountHolder,
      'relationship': relationship,
      'bankDocumentUrl': bankDocumentUrl,
      'createdAt': createdAt.toIso8601String(),
      'isSynced': isSynced ? 1 : 0,
      'syncError': syncError,
    };
  }

  factory FarmerProfile.fromMap(Map<String, dynamic> map) {
    return FarmerProfile(
      id: map['id']?.toString() ?? '',
      serverRecordId: map['serverRecordId']?.toString(),
      familyCode: map['familyCode']?.toString() ?? '',
      farmerName: map['farmerName']?.toString() ?? '',
      village: map['village']?.toString() ?? '',
      phone: map['phone']?.toString(),
      paymentMethod: map['paymentMethod']?.toString() ?? 'Bank Transfer',
      bankName: map['bankName']?.toString(),
      accountNumber: map['accountNumber']?.toString(),
      accountHolder: map['accountHolder']?.toString(),
      relationship: map['relationship']?.toString() ?? 'Self',
      bankDocumentUrl: map['bankDocumentUrl']?.toString(),
      createdAt: SafeParse.toDateTime(map['createdAt']),
      isSynced: SafeParse.toBool(map['isSynced']),
      syncError: map['syncError']?.toString(),
    );
  }

  Map<String, dynamic> toPostJson({String? uploadedPhotoUrl}) {
    return {
      if (serverRecordId != null && serverRecordId!.isNotEmpty) 'serverRecordId': serverRecordId,
      'familyCode': familyCode,
      'farmerName': farmerName,
      'village': village,
      'phone': phone ?? '',
      'paymentMethod': paymentMethod,
      'bankName': paymentMethod == 'Bank Transfer' ? bankName : 'Cash',
      'accountNumber': accountNumber ?? '',
      'accountHolder': accountHolder ?? farmerName,
      'relationship': relationship,
      'bankDocumentUrl': uploadedPhotoUrl ?? bankDocumentUrl ?? '',
    };
  }
}
