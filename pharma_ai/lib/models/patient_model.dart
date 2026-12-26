import 'model_helpers.dart';

/// Firestore document model for `patients/{patientId}`.
class PatientProfile {
  const PatientProfile({
    required this.id,
    required this.patientUid,
    required this.assignedPharmacistId,
    required this.name,
    this.assignedPharmacistName = '',
    this.assignedPharmacyName = '',
    this.linkedInviteCode = '',
    this.linkedAt,
    this.phone = '',
    this.email = '',
    this.age,
    this.gender,
    this.bloodType,
    this.allergies = const [],
    this.conditions = const [],
    this.emergencyContact,
    this.notes = '',
    this.createdAt,
    this.updatedAt,
  });

  final String id;
  final String patientUid;
  final String assignedPharmacistId;
  final String assignedPharmacistName;
  final String assignedPharmacyName;
  final String linkedInviteCode;
  final DateTime? linkedAt;
  final String name;
  final String phone;
  final String email;
  final int? age;
  final String? gender;
  final String? bloodType;
  final List<String> allergies;
  final List<String> conditions;
  final String? emergencyContact;
  final String notes;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isLinked => assignedPharmacistId.isNotEmpty;

  factory PatientProfile.fromMap(Map<String, dynamic> map, String id) {
    return PatientProfile(
      id: id,
      patientUid: (map['patientUid'] as String?) ?? id,
      assignedPharmacistId: (map['assignedPharmacistId'] as String?) ?? '',
      assignedPharmacistName: (map['assignedPharmacistName'] as String?) ?? '',
      assignedPharmacyName: (map['assignedPharmacyName'] as String?) ?? '',
      linkedInviteCode: (map['linkedInviteCode'] as String?) ?? '',
      linkedAt: parseDateTime(map['linkedAt']),
      name: (map['name'] as String?) ?? '',
      phone: (map['phone'] as String?) ?? '',
      email: (map['email'] as String?) ?? '',
      age: (map['age'] as num?)?.toInt(),
      gender: map['gender'] as String?,
      bloodType: map['bloodType'] as String?,
      allergies: parseStringList(map['allergies']),
      conditions: parseStringList(map['conditions']),
      emergencyContact: map['emergencyContact'] as String?,
      notes: (map['notes'] as String?) ?? '',
      createdAt: parseDateTime(map['createdAt']),
      updatedAt: parseDateTime(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'patientUid': patientUid,
      'assignedPharmacistId': assignedPharmacistId,
      'assignedPharmacistName': assignedPharmacistName,
      'assignedPharmacyName': assignedPharmacyName,
      'linkedInviteCode': linkedInviteCode,
      if (linkedAt != null) 'linkedAt': toTimestamp(linkedAt),
      'name': name,
      'phone': phone,
      'email': email,
      if (age != null) 'age': age,
      if (gender != null) 'gender': gender,
      if (bloodType != null) 'bloodType': bloodType,
      'allergies': allergies,
      'conditions': conditions,
      if (emergencyContact != null) 'emergencyContact': emergencyContact,
      'notes': notes,
      if (createdAt != null) 'createdAt': toTimestamp(createdAt),
      if (updatedAt != null) 'updatedAt': toTimestamp(updatedAt),
    };
  }
}
