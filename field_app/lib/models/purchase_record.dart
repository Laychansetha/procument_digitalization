import 'dart:convert';
import '../utils/safe_parse.dart';

class PurchaseRecord {
  final String id;
  final String? serverRecordId;
  final String familyCode;
  final String farmerName;
  final String village;
  final String variety;
  final String grade;
  final double standardPrice;
  final double additionalPrice;
  final double finalPrice;
  final int sacks;
  final List<double> sackWeights;
  final double totalWeight;
  final double totalPayment;
  final double seedBorrowed;
  final double seedRepayment;
  final double seedDeduction;
  final double additionalPremium;
  final double netPayment;
  final String? signatureFarmer;
  final String? signatureStaff;
  final String? specsRecordId;
  final String? transportRecordId;
  final String status;
  final DateTime createdAt;
  final bool isSynced;
  final String? syncError;

  PurchaseRecord({
    required this.id,
    this.serverRecordId,
    required this.familyCode,
    required this.farmerName,
    required this.village,
    required this.variety,
    required this.grade,
    required this.standardPrice,
    this.additionalPrice = 0.0,
    required this.finalPrice,
    int? sacks,
    this.sackWeights = const [],
    required this.totalWeight,
    required this.totalPayment,
    this.seedBorrowed = 0.0,
    this.seedRepayment = 0.0,
    this.seedDeduction = 0.0,
    this.additionalPremium = 0.0,
    required this.netPayment,
    this.signatureFarmer,
    this.signatureStaff,
    this.specsRecordId,
    this.transportRecordId,
    this.status = 'PENDING',
    required this.createdAt,
    this.isSynced = false,
    this.syncError,
  }) : sacks = sacks ?? sackWeights.length;

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      'serverRecordId': serverRecordId,
      'familyCode': familyCode,
      'farmerName': farmerName,
      'village': village,
      'variety': variety,
      'grade': grade,
      'standardPrice': standardPrice,
      'additionalPrice': additionalPrice,
      'finalPrice': finalPrice,
      'sackWeightsJson': jsonEncode({'sacks': sacks}),
      'totalWeight': totalWeight,
      'totalPayment': totalPayment,
      'seedBorrowed': seedBorrowed,
      'seedRepayment': seedRepayment,
      'seedDeduction': seedDeduction,
      'additionalPremium': additionalPremium,
      'netPayment': netPayment,
      'signatureFarmer': signatureFarmer,
      'signatureStaff': signatureStaff,
      'specsRecordId': specsRecordId,
      'transportRecordId': transportRecordId,
      'status': status,
      'createdAt': createdAt.toIso8601String(),
      'isSynced': isSynced ? 1 : 0,
      'syncError': syncError,
    };
  }

  factory PurchaseRecord.fromMap(Map<String, dynamic> map) {
    int parsedSacks = SafeParse.toInt(map['sacks']);
    List<double> weights = [];
    if (map['sackWeightsJson'] != null) {
      final decoded = SafeParse.tryJsonDecode(map['sackWeightsJson']?.toString());
      if (decoded is Map) {
        parsedSacks = SafeParse.toInt(decoded['sacks'], parsedSacks);
      } else if (decoded is List) {
        weights = decoded.map((e) => SafeParse.toDouble(e)).toList();
        if (parsedSacks == 0) parsedSacks = weights.length;
      }
    }

    return PurchaseRecord(
      id: map['id']?.toString() ?? '',
      serverRecordId: map['serverRecordId']?.toString(),
      familyCode: map['familyCode']?.toString() ?? '',
      farmerName: map['farmerName']?.toString() ?? '',
      village: map['village']?.toString() ?? '',
      variety: map['variety']?.toString() ?? 'Red Jasmine',
      grade: map['grade']?.toString() ?? 'A1',
      standardPrice: SafeParse.toDouble(map['standardPrice']),
      additionalPrice: SafeParse.toDouble(map['additionalPrice']),
      finalPrice: SafeParse.toDouble(map['finalPrice']),
      sacks: parsedSacks,
      sackWeights: weights,
      totalWeight: SafeParse.toDouble(map['totalWeight']),
      totalPayment: SafeParse.toDouble(map['totalPayment']),
      seedBorrowed: SafeParse.toDouble(map['seedBorrowed']),
      seedRepayment: SafeParse.toDouble(map['seedRepayment']),
      seedDeduction: SafeParse.toDouble(map['seedDeduction']),
      additionalPremium: SafeParse.toDouble(map['additionalPremium']),
      netPayment: SafeParse.toDouble(map['netPayment']),
      signatureFarmer: map['signatureFarmer']?.toString(),
      signatureStaff: map['signatureStaff']?.toString(),
      specsRecordId: map['specsRecordId']?.toString(),
      transportRecordId: map['transportRecordId']?.toString(),
      status: map['status']?.toString() ?? 'PENDING',
      createdAt: SafeParse.toDateTime(map['createdAt']),
      isSynced: SafeParse.toBool(map['isSynced']),
      syncError: map['syncError']?.toString(),
    );
  }

  Map<String, dynamic> toPostJson() {
    return {
      'familyCode': familyCode,
      'farmerName': farmerName,
      'village': village,
      'totalWeight': totalWeight,
      'totalPayment': totalPayment,
      'seedBorrowed': seedBorrowed,
      'seedRepayment': seedRepayment,
      'seedDeduction': seedDeduction,
      'additionalPremium': additionalPremium,
      'netPayment': netPayment,
      'signatureFarmer': signatureFarmer ?? '',
      'signatureStaff': signatureStaff ?? '',
      'specsRecordId': specsRecordId,
      'items': [
        {
          'variety': variety,
          'grade': grade,
          'standardPrice': standardPrice,
          'additionalPrice': additionalPrice,
          'finalPrice': finalPrice,
          'sacks': sacks,
          'quantity': totalWeight,
          'totalValue': totalPayment,
          'sackWeights': null,
        }
      ],
    };
  }
}
