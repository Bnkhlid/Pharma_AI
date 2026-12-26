import 'model_helpers.dart';

/// Firestore document model for `medications/{medicationId}`.
class PatientMedication {
  const PatientMedication({
    required this.id,
    required this.patientId,
    required this.medicineName,
    required this.dosage,
    required this.frequency,
    this.pharmacistId,
    this.treatmentPlanId,
    this.medicineId,
    this.route = 'oral',
    this.instructions = '',
    this.startDate,
    this.endDate,
    this.isActive = true,
    this.remainingQuantity = 30,
    this.refillThreshold = 5,
    this.refillsRemaining = 0,
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String patientId;
  final String? pharmacistId;
  final String? treatmentPlanId;
  final String? medicineId;
  final String medicineName;
  final String dosage;
  final String frequency;
  final String route;
  final String instructions;
  final DateTime? startDate;
  final DateTime? endDate;
  final bool isActive;
  final int remainingQuantity;
  final int refillThreshold;
  final int refillsRemaining;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get needsRefill => isActive && remainingQuantity <= refillThreshold;

  factory PatientMedication.fromMap(Map<String, dynamic> map, String id) {
    return PatientMedication(
      id: id,
      patientId: (map['patientId'] as String?) ?? '',
      pharmacistId: map['pharmacistId'] as String?,
      treatmentPlanId: map['treatmentPlanId'] as String?,
      medicineId: map['medicineId'] as String?,
      medicineName: (map['medicineName'] as String?) ?? '',
      dosage: (map['dosage'] as String?) ?? '',
      frequency: (map['frequency'] as String?) ?? '',
      route: (map['route'] as String?) ?? 'oral',
      instructions: (map['instructions'] as String?) ?? '',
      startDate: parseDateTime(map['startDate']),
      endDate: parseDateTime(map['endDate']),
      isActive: (map['isActive'] as bool?) ?? true,
      remainingQuantity: (map['remainingQuantity'] as num?)?.toInt() ?? 30,
      refillThreshold: (map['refillThreshold'] as num?)?.toInt() ?? 5,
      refillsRemaining: (map['refillsRemaining'] as num?)?.toInt() ?? 0,
      createdAt: parseDateTime(map['createdAt']),
      updatedAt: parseDateTime(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'patientId': patientId,
      if (pharmacistId != null) 'pharmacistId': pharmacistId,
      if (treatmentPlanId != null) 'treatmentPlanId': treatmentPlanId,
      if (medicineId != null) 'medicineId': medicineId,
      'medicineName': medicineName,
      'dosage': dosage,
      'frequency': frequency,
      'route': route,
      'instructions': instructions,
      if (startDate != null) 'startDate': toTimestamp(startDate),
      if (endDate != null) 'endDate': toTimestamp(endDate),
      'isActive': isActive,
      'remainingQuantity': remainingQuantity,
      'refillThreshold': refillThreshold,
      'refillsRemaining': refillsRemaining,
      if (createdAt != null) 'createdAt': toTimestamp(createdAt),
      if (updatedAt != null) 'updatedAt': toTimestamp(updatedAt),
    };
  }
}
