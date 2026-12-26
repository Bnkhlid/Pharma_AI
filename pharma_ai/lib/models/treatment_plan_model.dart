import 'model_helpers.dart';

/// Firestore document model for `treatmentPlans/{planId}`.
class TreatmentPlan {
  const TreatmentPlan({
    required this.id,
    required this.patientId,
    required this.pharmacistId,
    required this.title,
    this.diagnosisSummary = '',
    this.status = 'active',
    this.startDate,
    this.endDate,
    this.notes = '',
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String patientId;
  final String pharmacistId;
  final String title;
  final String diagnosisSummary;
  final String status;
  final DateTime? startDate;
  final DateTime? endDate;
  final String notes;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  factory TreatmentPlan.fromMap(Map<String, dynamic> map, String id) {
    return TreatmentPlan(
      id: id,
      patientId: (map['patientId'] as String?) ?? '',
      pharmacistId: (map['pharmacistId'] as String?) ?? '',
      title: (map['title'] as String?) ?? '',
      diagnosisSummary: (map['diagnosisSummary'] as String?) ?? '',
      status: (map['status'] as String?) ?? 'active',
      startDate: parseDateTime(map['startDate']),
      endDate: parseDateTime(map['endDate']),
      notes: (map['notes'] as String?) ?? '',
      createdAt: parseDateTime(map['createdAt']),
      updatedAt: parseDateTime(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'patientId': patientId,
      'pharmacistId': pharmacistId,
      'title': title,
      'diagnosisSummary': diagnosisSummary,
      'status': status,
      if (startDate != null) 'startDate': toTimestamp(startDate),
      if (endDate != null) 'endDate': toTimestamp(endDate),
      'notes': notes,
      if (createdAt != null) 'createdAt': toTimestamp(createdAt),
      if (updatedAt != null) 'updatedAt': toTimestamp(updatedAt),
    };
  }
}
