import 'model_helpers.dart';

enum DoseStatus {
  pending,
  taken,
  missed,
  skipped;

  static DoseStatus fromString(String? value) {
    return DoseStatus.values.firstWhere(
      (e) => e.name == value,
      orElse: () => DoseStatus.pending,
    );
  }
}

/// Firestore document model for `doseLogs/{logId}`.
class DoseLog {
  const DoseLog({
    required this.id,
    required this.patientId,
    required this.medicationId,
    required this.medicineName,
    this.pharmacistId,
    this.reminderId,
    this.scheduledAt,
    this.takenAt,
    this.status = DoseStatus.pending,
    this.notes = '',
  });

  final String id;
  final String patientId;
  final String? pharmacistId;
  final String medicationId;
  final String? reminderId;
  final String medicineName;
  final DateTime? scheduledAt;
  final DateTime? takenAt;
  final DoseStatus status;
  final String notes;

  factory DoseLog.fromMap(Map<String, dynamic> map, String id) {
    return DoseLog(
      id: id,
      patientId: (map['patientId'] as String?) ?? '',
      pharmacistId: map['pharmacistId'] as String?,
      medicationId: (map['medicationId'] as String?) ?? '',
      reminderId: map['reminderId'] as String?,
      medicineName: (map['medicineName'] as String?) ?? '',
      scheduledAt: parseDateTime(map['scheduledAt']),
      takenAt: parseDateTime(map['takenAt']),
      status: DoseStatus.fromString(map['status'] as String?),
      notes: (map['notes'] as String?) ?? '',
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'patientId': patientId,
      if (pharmacistId != null) 'pharmacistId': pharmacistId,
      'medicationId': medicationId,
      if (reminderId != null) 'reminderId': reminderId,
      'medicineName': medicineName,
      if (scheduledAt != null) 'scheduledAt': toTimestamp(scheduledAt),
      if (takenAt != null) 'takenAt': toTimestamp(takenAt),
      'status': status.name,
      'notes': notes,
    };
  }
}
