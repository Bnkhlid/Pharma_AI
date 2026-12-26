import 'package:cloud_firestore/cloud_firestore.dart';

/// Shared Firestore serialization helpers used across Pharma AI models.
DateTime? parseDateTime(dynamic value) {
  if (value == null) return null;
  if (value is Timestamp) return value.toDate();
  if (value is DateTime) return value;
  if (value is String) return DateTime.tryParse(value);
  if (value is int) return DateTime.fromMillisecondsSinceEpoch(value);
  return null;
}

Timestamp? toTimestamp(DateTime? value) =>
    value == null ? null : Timestamp.fromDate(value);

List<String> parseStringList(dynamic value) {
  if (value is Iterable) {
    return value.map((e) => e.toString()).toList();
  }
  return const [];
}
