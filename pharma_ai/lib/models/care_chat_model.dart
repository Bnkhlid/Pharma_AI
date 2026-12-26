import 'model_helpers.dart';

/// Deterministic chat thread between a linked pharmacist-patient pair:
/// `careThreads/{pharmacistId}_{patientId}`.
class CareThread {
  const CareThread({
    required this.id,
    required this.pharmacistId,
    required this.patientId,
    this.pharmacistName = '',
    this.patientName = '',
    this.pharmacyName = '',
    this.lastMessage = '',
    this.lastSenderId = '',
    this.lastMessageAt,
    this.unreadByPharmacist = 0,
    this.unreadByPatient = 0,
    this.lastDeliveredToPharmacistAt,
    this.lastDeliveredToPatientAt,
    this.lastReadByPharmacistAt,
    this.lastReadByPatientAt,
  });

  final String id;
  final String pharmacistId;
  final String patientId;
  final String pharmacistName;
  final String patientName;
  final String pharmacyName;
  final String lastMessage;
  final String lastSenderId;
  final DateTime? lastMessageAt;
  final int unreadByPharmacist;
  final int unreadByPatient;
  final DateTime? lastDeliveredToPharmacistAt;
  final DateTime? lastDeliveredToPatientAt;
  final DateTime? lastReadByPharmacistAt;
  final DateTime? lastReadByPatientAt;

  static String threadIdFor(String pharmacistId, String patientId) =>
      '${pharmacistId}_$patientId';

  factory CareThread.fromMap(Map<String, dynamic> map, String id) {
    return CareThread(
      id: id,
      pharmacistId: (map['pharmacistId'] as String?) ?? '',
      patientId: (map['patientId'] as String?) ?? '',
      pharmacistName: (map['pharmacistName'] as String?) ?? '',
      patientName: (map['patientName'] as String?) ?? '',
      pharmacyName: (map['pharmacyName'] as String?) ?? '',
      lastMessage: (map['lastMessage'] as String?) ?? '',
      lastSenderId: (map['lastSenderId'] as String?) ?? '',
      lastMessageAt: parseDateTime(map['lastMessageAt']),
      unreadByPharmacist: (map['unreadByPharmacist'] as num?)?.toInt() ?? 0,
      unreadByPatient: (map['unreadByPatient'] as num?)?.toInt() ?? 0,
      lastDeliveredToPharmacistAt:
          parseDateTime(map['lastDeliveredToPharmacistAt']),
      lastDeliveredToPatientAt:
          parseDateTime(map['lastDeliveredToPatientAt']),
      lastReadByPharmacistAt: parseDateTime(map['lastReadByPharmacistAt']),
      lastReadByPatientAt: parseDateTime(map['lastReadByPatientAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'pharmacistId': pharmacistId,
      'patientId': patientId,
      'pharmacistName': pharmacistName,
      'patientName': patientName,
      'pharmacyName': pharmacyName,
      'lastMessage': lastMessage,
      'lastSenderId': lastSenderId,
      if (lastMessageAt != null) 'lastMessageAt': toTimestamp(lastMessageAt),
      'unreadByPharmacist': unreadByPharmacist,
      'unreadByPatient': unreadByPatient,
      if (lastDeliveredToPharmacistAt != null)
        'lastDeliveredToPharmacistAt':
            toTimestamp(lastDeliveredToPharmacistAt),
      if (lastDeliveredToPatientAt != null)
        'lastDeliveredToPatientAt': toTimestamp(lastDeliveredToPatientAt),
      if (lastReadByPharmacistAt != null)
        'lastReadByPharmacistAt': toTimestamp(lastReadByPharmacistAt),
      if (lastReadByPatientAt != null)
        'lastReadByPatientAt': toTimestamp(lastReadByPatientAt),
    };
  }
}

enum CareMessageTickState {
  pending,
  sent,
  delivered,
  read,
  failed,
}

/// Immutable (except sender delete-for-everyone) message inside
/// `careThreads/{threadId}/messages/{messageId}`.
class CareMessage {
  const CareMessage({
    required this.id,
    required this.threadId,
    required this.senderId,
    required this.senderRole,
    required this.senderName,
    required this.text,
    required this.createdAt,
    this.deletedForEveryone = false,
    this.deletedAt,
  });

  final String id;
  final String threadId;
  final String senderId;
  final String senderRole;
  final String senderName;
  final String text;
  final DateTime createdAt;
  final bool deletedForEveryone;
  final DateTime? deletedAt;

  /// Resolves WhatsApp-style delivery/read state from local outbox + thread watermarks.
  CareMessageTickState tickState({
    required bool isPendingInOutbox,
    required bool isFailedInOutbox,
    CareThread? thread,
    required bool isSenderPharmacist,
  }) {
    if (isFailedInOutbox) return CareMessageTickState.failed;
    if (isPendingInOutbox) return CareMessageTickState.pending;
    if (thread != null) {
      final peerReadAt = isSenderPharmacist
          ? thread.lastReadByPatientAt
          : thread.lastReadByPharmacistAt;
      if (peerReadAt != null && !createdAt.isAfter(peerReadAt)) {
        return CareMessageTickState.read;
      }
      final peerDeliveredAt = isSenderPharmacist
          ? thread.lastDeliveredToPatientAt
          : thread.lastDeliveredToPharmacistAt;
      if (peerDeliveredAt != null && !createdAt.isAfter(peerDeliveredAt)) {
        return CareMessageTickState.delivered;
      }
    }
    return CareMessageTickState.sent;
  }

  factory CareMessage.fromMap(
    Map<String, dynamic> map,
    String id,
    String threadId,
  ) {
    return CareMessage(
      id: id,
      threadId: threadId,
      senderId: (map['senderId'] as String?) ?? '',
      senderRole: (map['senderRole'] as String?) ?? 'patient',
      senderName: (map['senderName'] as String?) ?? '',
      text: (map['text'] as String?) ?? '',
      createdAt: parseDateTime(map['createdAt']) ?? DateTime.now(),
      deletedForEveryone: (map['deletedForEveryone'] as bool?) ?? false,
      deletedAt: parseDateTime(map['deletedAt']),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'senderId': senderId,
      'senderRole': senderRole,
      'senderName': senderName,
      'text': text,
      'createdAt': toTimestamp(createdAt),
      if (deletedForEveryone) 'deletedForEveryone': true,
      if (deletedAt != null) 'deletedAt': toTimestamp(deletedAt),
    };
  }
}
