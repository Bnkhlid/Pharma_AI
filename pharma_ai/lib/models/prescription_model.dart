import 'model_helpers.dart';

enum PrescriptionStatus {
  pendingVerification,
  verified,
  rejected;

  static PrescriptionStatus fromString(String? value) {
    return PrescriptionStatus.values.firstWhere(
      (e) => e.name == value,
      orElse: () => PrescriptionStatus.pendingVerification,
    );
  }
}

/// Firestore document model for `prescriptions/{prescriptionId}`.
/// Stores only extracted prescription metadata and verification status in Firestore
/// (no local bytes or base64 image payloads). OCR results require pharmacist verification.
class Prescription {
  const Prescription({
    required this.id,
    required this.patientId,
    this.imageUrl,
    this.localImageName,
    this.pharmacistId,
    this.ocrRawText = '',
    this.parsedMedicines = const [],
    this.verifiedByPharmacist = false,
    this.verifiedByUid,
    this.verifiedAt,
    this.status = PrescriptionStatus.pendingVerification,
    this.notes = '',
    this.createdAt,
  });

  final String id;
  final String patientId;
  final String? pharmacistId;
  final String? imageUrl;
  final String? localImageName;
  final String ocrRawText;
  final List<String> parsedMedicines;
  final bool verifiedByPharmacist;
  final String? verifiedByUid;
  final DateTime? verifiedAt;
  final PrescriptionStatus status;
  final String notes;
  final DateTime? createdAt;

  factory Prescription.fromMap(Map<String, dynamic> map, String id) {
    return Prescription(
      id: id,
      patientId: (map['patientId'] as String?) ?? '',
      pharmacistId: map['pharmacistId'] as String?,
      imageUrl: map['imageUrl'] as String?,
      localImageName: map['localImageName'] as String?,
      ocrRawText: (map['ocrRawText'] as String?) ?? '',
      parsedMedicines: parseStringList(map['parsedMedicines']),
      verifiedByPharmacist: (map['verifiedByPharmacist'] as bool?) ?? false,
      verifiedByUid: map['verifiedByUid'] as String?,
      verifiedAt: parseDateTime(map['verifiedAt']),
      status: PrescriptionStatus.fromString(map['status'] as String?),
      notes: (map['notes'] as String?) ?? '',
      createdAt: parseDateTime(map['createdAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'patientId': patientId,
      if (pharmacistId != null) 'pharmacistId': pharmacistId,
      if (imageUrl != null && imageUrl!.isNotEmpty) 'imageUrl': imageUrl,
      if (localImageName != null && localImageName!.isNotEmpty)
        'localImageName': localImageName,
      'ocrRawText': ocrRawText,
      'parsedMedicines': parsedMedicines,
      'verifiedByPharmacist': verifiedByPharmacist,
      if (verifiedByUid != null) 'verifiedByUid': verifiedByUid,
      if (verifiedAt != null) 'verifiedAt': toTimestamp(verifiedAt),
      'status': status.name,
      'notes': notes,
      if (createdAt != null) 'createdAt': toTimestamp(createdAt),
    };
  }
}
