import 'dart:math';

import 'model_helpers.dart';

/// Single-use, expiring pharmacist-to-patient invite code stored in `inviteCodes/{code}`.
class InviteCode {
  const InviteCode({
    required this.code,
    required this.pharmacistId,
    required this.pharmacistName,
    this.pharmacyName = '',
    this.createdAt,
    required this.expiresAt,
    this.used = false,
    this.usedByPatientId,
    this.usedAt,
  });

  final String code;
  final String pharmacistId;
  final String pharmacistName;
  final String pharmacyName;
  final DateTime? createdAt;
  final DateTime expiresAt;
  final bool used;
  final String? usedByPatientId;
  final DateTime? usedAt;

  static const String _alphabet = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
  static final RegExp _codeRegex =
      RegExp(r'^[ABCDEFGHJKLMNPQRSTUVWXYZ23456789]{8}$');

  /// Generates a cryptographically secure 8-character code (32^8 = 2^40 entropy).
  static String generateCode({int length = 8}) {
    final rng = Random.secure();
    return List.generate(
      length,
      (_) => _alphabet[rng.nextInt(_alphabet.length)],
    ).join();
  }

  /// Encodes ONLY the single-use invite code into a minimal deep-link QR payload
  /// (no patient data, no tokens, no personal information).
  static String encodeQrPayload(String code) {
    final normalized = code.trim().toUpperCase();
    return 'pharmaai://invite/$normalized';
  }

  /// Strictly parses either `pharmaai://invite/<CODE>` (no query/extra path)
  /// or a bare 8-character invite code. Returns `null` for anything malformed.
  static String? parseQrPayload(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;

    // Case 1: bare 8-char code
    final upper = trimmed.toUpperCase();
    if (_codeRegex.hasMatch(upper)) {
      return upper;
    }

    // Case 2: strict pharmaai://invite/<CODE> URI (reject query params / fragments / extra segments)
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;
    if (uri.scheme.toLowerCase() != 'pharmaai') return null;
    if (uri.host.toLowerCase() != 'invite') return null;
    if (uri.hasQuery || uri.hasFragment) return null;
    final segments = uri.pathSegments;
    if (segments.length != 1) return null;
    final candidate = segments.first.trim().toUpperCase();
    if (!_codeRegex.hasMatch(candidate)) return null;
    return candidate;
  }

  bool get isExpired => DateTime.now().isAfter(expiresAt);
  bool get isUsable => !used && !isExpired;

  factory InviteCode.fromMap(Map<String, dynamic> map, String id) {
    return InviteCode(
      code: (map['code'] as String?) ?? id,
      pharmacistId: (map['pharmacistId'] as String?) ?? '',
      pharmacistName: (map['pharmacistName'] as String?) ?? '',
      pharmacyName: (map['pharmacyName'] as String?) ?? '',
      createdAt: parseDateTime(map['createdAt']),
      expiresAt: parseDateTime(map['expiresAt']) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      used: (map['used'] as bool?) ?? false,
      usedByPatientId: map['usedByPatientId'] as String?,
      usedAt: parseDateTime(map['usedAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'code': code,
      'pharmacistId': pharmacistId,
      'pharmacistName': pharmacistName,
      'pharmacyName': pharmacyName,
      if (createdAt != null) 'createdAt': toTimestamp(createdAt),
      'expiresAt': toTimestamp(expiresAt),
      'used': used,
      if (usedByPatientId != null) 'usedByPatientId': usedByPatientId,
      if (usedAt != null) 'usedAt': toTimestamp(usedAt),
    };
  }
}
