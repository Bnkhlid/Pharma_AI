import 'model_helpers.dart';

/// Message item used in the AI Assistant conversation thread and persisted
/// per-user in `users/{uid}/aiMessages/{messageId}`.
class AiChatMessage {
  const AiChatMessage({
    required this.id,
    required this.isUser,
    required this.content,
    required this.timestamp,
    this.disclaimer,
    this.isError = false,
    this.provider,
    this.model,
  });

  final String id;
  final bool isUser;
  final String content;
  final DateTime timestamp;
  final String? disclaimer;
  final bool isError;
  final String? provider;
  final String? model;

  factory AiChatMessage.fromMap(Map<String, dynamic> map, String id) {
    return AiChatMessage(
      id: id,
      isUser: (map['isUser'] as bool?) ?? false,
      content: (map['content'] as String?) ?? '',
      timestamp: parseDateTime(map['timestamp']) ?? DateTime.now(),
      disclaimer: map['disclaimer'] as String?,
      isError: (map['isError'] as bool?) ?? false,
      provider: map['provider'] as String?,
      model: map['model'] as String?,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'isUser': isUser,
      'content': content,
      'timestamp': toTimestamp(timestamp),
      if (disclaimer != null) 'disclaimer': disclaimer,
      if (isError) 'isError': true,
      if (provider != null && provider!.isNotEmpty) 'provider': provider,
      if (model != null && model!.isNotEmpty) 'model': model,
    };
  }
}
