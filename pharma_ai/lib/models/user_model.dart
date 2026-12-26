import 'model_helpers.dart';

enum UserRole {
  pharmacist,
  patient;

  static UserRole fromString(String? value) {
    return value == 'pharmacist' ? UserRole.pharmacist : UserRole.patient;
  }
}

/// Firestore document model for `users/{uid}`.
class AppUser {
  const AppUser({
    required this.uid,
    required this.name,
    required this.email,
    required this.phone,
    required this.role,
    this.locale = 'en',
    this.themeMode = 'light',
    this.photoUrl,
    this.licenseNumber,
    this.pharmacyName,
    this.allergies = const [],
    this.chronicConditions = const [],
    this.fcmTokens = const [],
    this.profileCompleted = false,
    this.createdAt,
    this.updatedAt,
  });

  final String uid;
  final String name;
  final String email;
  final String phone;
  final UserRole role;
  final String locale;
  final String themeMode;
  final String? photoUrl;
  final String? licenseNumber;
  final String? pharmacyName;
  final List<String> allergies;
  final List<String> chronicConditions;
  final List<String> fcmTokens;
  final bool profileCompleted;
  final DateTime? createdAt;
  final DateTime? updatedAt;

  bool get isPharmacist => role == UserRole.pharmacist;
  bool get isPatient => role == UserRole.patient;

  factory AppUser.fromMap(Map<String, dynamic> map, {String? id}) {
    return AppUser(
      uid: (map['uid'] as String?) ?? id ?? '',
      name: (map['name'] as String?) ?? '',
      email: (map['email'] as String?) ?? '',
      phone: (map['phone'] as String?) ?? '',
      role: UserRole.fromString(map['role'] as String?),
      locale: (map['locale'] as String?) ?? 'en',
      themeMode: (map['themeMode'] as String?) ?? 'light',
      photoUrl: map['photoUrl'] as String?,
      licenseNumber: map['licenseNumber'] as String?,
      pharmacyName: map['pharmacyName'] as String?,
      allergies: parseStringList(map['allergies']),
      chronicConditions: parseStringList(map['chronicConditions']),
      fcmTokens: parseStringList(map['fcmTokens']),
      profileCompleted: (map['profileCompleted'] as bool?) ?? false,
      createdAt: parseDateTime(map['createdAt']),
      updatedAt: parseDateTime(map['updatedAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'uid': uid,
      'name': name,
      'email': email,
      'phone': phone,
      'role': role.name,
      'locale': locale,
      'themeMode': themeMode,
      if (photoUrl != null) 'photoUrl': photoUrl,
      if (licenseNumber != null) 'licenseNumber': licenseNumber,
      if (pharmacyName != null) 'pharmacyName': pharmacyName,
      'allergies': allergies,
      'chronicConditions': chronicConditions,
      'fcmTokens': fcmTokens,
      'profileCompleted': profileCompleted,
      if (createdAt != null) 'createdAt': toTimestamp(createdAt),
      if (updatedAt != null) 'updatedAt': toTimestamp(updatedAt),
    };
  }

  AppUser copyWith({
    String? name,
    String? email,
    String? phone,
    UserRole? role,
    String? locale,
    String? themeMode,
    String? photoUrl,
    String? licenseNumber,
    String? pharmacyName,
    List<String>? allergies,
    List<String>? chronicConditions,
    List<String>? fcmTokens,
    bool? profileCompleted,
    DateTime? updatedAt,
  }) {
    return AppUser(
      uid: uid,
      name: name ?? this.name,
      email: email ?? this.email,
      phone: phone ?? this.phone,
      role: role ?? this.role,
      locale: locale ?? this.locale,
      themeMode: themeMode ?? this.themeMode,
      photoUrl: photoUrl ?? this.photoUrl,
      licenseNumber: licenseNumber ?? this.licenseNumber,
      pharmacyName: pharmacyName ?? this.pharmacyName,
      allergies: allergies ?? this.allergies,
      chronicConditions: chronicConditions ?? this.chronicConditions,
      fcmTokens: fcmTokens ?? this.fcmTokens,
      profileCompleted: profileCompleted ?? this.profileCompleted,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }
}
