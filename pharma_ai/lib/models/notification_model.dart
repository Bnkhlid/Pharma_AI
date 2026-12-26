import 'model_helpers.dart';

enum NotificationType {
  reminder,
  refill,
  interaction,
  prescription,
  pharmacistAlert,
  system;

  static NotificationType fromString(String? value) {
    if (value == 'pharmacist_alert' || value == 'pharmacistAlert') {
      return NotificationType.pharmacistAlert;
    }
    return NotificationType.values.firstWhere(
      (e) => e.name == value,
      orElse: () => NotificationType.system,
    );
  }
}

/// Firestore document model for `notifications/{notificationId}`.
class AppNotification {
  const AppNotification({
    required this.id,
    required this.userId,
    required this.title,
    required this.body,
    this.type = NotificationType.system,
    this.isRead = false,
    this.referenceId,
    this.senderId,
    this.senderName,
    this.createdAt,
  });

  final String id;
  final String userId;
  final String title;
  final String body;
  final NotificationType type;
  final bool isRead;
  final String? referenceId;
  final String? senderId;
  final String? senderName;
  final DateTime? createdAt;

  factory AppNotification.fromMap(Map<String, dynamic> map, String id) {
    return AppNotification(
      id: id,
      userId: (map['userId'] as String?) ?? '',
      title: (map['title'] as String?) ?? '',
      body: (map['body'] as String?) ?? '',
      type: NotificationType.fromString(map['type'] as String?),
      isRead: (map['isRead'] as bool?) ?? false,
      referenceId: map['referenceId'] as String?,
      senderId: map['senderId'] as String?,
      senderName: map['senderName'] as String?,
      createdAt: parseDateTime(map['createdAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'userId': userId,
      'title': title,
      'body': body,
      'type': type.name,
      'isRead': isRead,
      if (referenceId != null) 'referenceId': referenceId,
      if (senderId != null) 'senderId': senderId,
      if (senderName != null) 'senderName': senderName,
      if (createdAt != null) 'createdAt': toTimestamp(createdAt),
    };
  }
}
