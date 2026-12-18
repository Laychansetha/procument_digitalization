import '../utils/safe_parse.dart';

class SpecsRecord {
  final String id;
  final String? serverRecordId;
  final String familyCode;
  final String farmerName;
  final String village;
  final String paddyType;
  final String selectedGrade;
  final bool isOrganic;
  final double moisture;
  final double foreignMatter;
  final double? wholeGrain;
  final double? brokenRice;
  final double? impurity;
  final bool isValid;
  final double basePrice;
  final double organicBonus; // Kept as 0.0 for backwards compatibility
  final double finalPrice;
  final DateTime createdAt;
  final bool isSynced;
  final String? syncError;

  SpecsRecord({
    required this.id,
    this.serverRecordId,
    required this.familyCode,
    required this.farmerName,
    required this.village,
    required this.paddyType,
    required this.selectedGrade,
    this.isOrganic = true,
    required this.moisture,
    required this.foreignMatter,
    this.wholeGrain,
    this.brokenRice,
    this.impurity,
    required this.isValid,
    required this.basePrice,
    this.organicBonus = 0.0,
    required this.finalPrice,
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
      'paddyType': paddyType,
      'selectedGrade': selectedGrade,
      'isOrganic': isOrganic ? 1 : 0,
      'moisture': moisture,
      'foreignMatter': foreignMatter,
      'wholeGrain': wholeGrain,
      'brokenRice': brokenRice,
      'impurity': impurity,
      'isValid': isValid ? 1 : 0,
      'basePrice': basePrice,
      'organicBonus': organicBonus,
      'finalPrice': finalPrice,
      'createdAt': createdAt.toIso8601String(),
      'isSynced': isSynced ? 1 : 0,
      'syncError': syncError,
    };
  }

  factory SpecsRecord.fromMap(Map<String, dynamic> map) {
    return SpecsRecord(
      id: map['id']?.toString() ?? '',
      serverRecordId: map['serverRecordId']?.toString(),
      familyCode: map['familyCode']?.toString() ?? '',
      farmerName: map['farmerName']?.toString() ?? '',
      village: map['village']?.toString() ?? '',
      paddyType: map['paddyType']?.toString() ?? '',
      selectedGrade: map['selectedGrade']?.toString() ?? '',
      isOrganic: SafeParse.toBool(map['isOrganic'], true),
      moisture: SafeParse.toDouble(map['moisture']),
      foreignMatter: SafeParse.toDouble(map['foreignMatter']),
      wholeGrain: SafeParse.toNullableDouble(map['wholeGrain']),
      brokenRice: SafeParse.toNullableDouble(map['brokenRice']),
      impurity: SafeParse.toNullableDouble(map['impurity']),
      isValid: SafeParse.toBool(map['isValid'], true),
      basePrice: SafeParse.toDouble(map['basePrice']),
      organicBonus: SafeParse.toDouble(map['organicBonus']),
      finalPrice: SafeParse.toDouble(map['finalPrice']),
      createdAt: SafeParse.toDateTime(map['createdAt']),
      isSynced: SafeParse.toBool(map['isSynced']),
      syncError: map['syncError']?.toString(),
    );
  }

  Map<String, dynamic> toPostJson() {
    return {
      if (serverRecordId != null && serverRecordId!.isNotEmpty) 'serverRecordId': serverRecordId,
      'familyCode': familyCode,
      'farmerName': farmerName,
      'village': village,
      'paddyType': paddyType,
      'selectedGrade': selectedGrade,
      'isOrganic': isOrganic,
      'moisture': moisture,
      'foreignMatter': foreignMatter,
      'wholeGrain': wholeGrain,
      'brokenRice': brokenRice,
      'impurity': impurity,
      'isValid': isValid,
      'basePrice': basePrice,
      'organicBonus': 0.0,
      'finalPrice': finalPrice,
    };
  }
}
