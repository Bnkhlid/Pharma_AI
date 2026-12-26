import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:http/http.dart' as http;

import '../core/constants/app_constants.dart';
import '../core/localization/app_localizations.dart';
import '../models/ai_conversation_model.dart';
import '../models/ai_message_model.dart';
import '../models/interaction_model.dart';
import 'remote_config_service.dart';

class AiApiException implements Exception {
  const AiApiException(this.statusCode, this.message, {this.code});

  final int statusCode;
  final String message;
  final String? code;

  @override
  String toString() => message;
}

/// Maps Worker/HTTP/Timeout errors into friendly localized EN/AR messages.
String localizedAiError(Object? error, AppLocalizations l10n) {
  if (error is TimeoutException) {
    return l10n.get('aiTimeoutError');
  }
  if (error is AiApiException) {
    if (error.statusCode == 401) return l10n.get('authFriendlyError');
    if (error.statusCode == 429 || error.code == 'RATE_LIMITED') {
      return l10n.get('aiRateLimitError');
    }
    if (error.statusCode == 503 ||
        error.code == 'UPSTREAM_RATE_LIMIT' ||
        error.code == 'ALL_PROVIDERS_UNAVAILABLE' ||
        error.code == 'NO_VISION_PROVIDER' ||
        error.message.toLowerCase().contains('rate limit')) {
      return l10n.get('aiUpstreamBusyError');
    }
    if (error.statusCode == 504 || error.code == 'UPSTREAM_TIMEOUT') {
      return l10n.get('aiTimeoutError');
    }
    if (error.statusCode == 413) {
      return l10n.get('ocrImageTooLarge');
    }
    return l10n.get('aiGenericError');
  }
  final raw = (error?.toString() ?? '').toLowerCase();
  if (raw.contains('timeout') || raw.contains('future not completed')) {
    return l10n.get('aiTimeoutError');
  }
  if (raw.contains('rate limit') || raw.contains('429')) {
    return l10n.get('aiUpstreamBusyError');
  }
  if (raw.contains('socket') ||
      raw.contains('network') ||
      raw.contains('clientexception')) {
    return l10n.get('networkError');
  }
  return l10n.get('aiGenericError');
}

/// Calls the Cloudflare Worker AI backend (`pharma-ai-api`) over HTTPS
/// with the current user's Firebase ID token attached in `Authorization: Bearer`.
class FunctionsService {
  FunctionsService({
    http.Client? client,
    this._auth,
    this._remoteConfig,
  }) : _client = client ?? http.Client();

  final http.Client _client;
  final FirebaseAuth? _auth;
  final RemoteConfigService? _remoteConfig;
  final Map<String, List<DrugInteractionResult>> _interactionCache = {};
  final Map<String, Map<String, dynamic>> _assistantCache = {};

  String get _baseUrl {
    final raw =
        _remoteConfig?.aiApiBaseUrl ?? AppConstants.defaultAiApiBaseUrl;
    return raw.replaceAll(RegExp(r'/+$'), '');
  }

  Future<Map<String, dynamic>> _postJson(
    String path,
    Map<String, dynamic> payload, {
    Duration timeout = const Duration(seconds: 25),
  }) async {
    final user = (_auth ?? FirebaseAuth.instance).currentUser;
    final token = await user?.getIdToken();
    if (token == null || token.isEmpty) {
      throw const AiApiException(401, 'Please sign in to use AI features.');
    }

    final uri = Uri.parse('$_baseUrl$path');
    final resp = await _client
        .post(
          uri,
          headers: {
            'Content-Type': 'application/json',
            'Authorization': 'Bearer $token',
          },
          body: jsonEncode(payload),
        )
        .timeout(timeout);

    Map<String, dynamic> decoded = {};
    if (resp.body.isNotEmpty) {
      final raw = jsonDecode(resp.body);
      if (raw is Map<String, dynamic>) {
        decoded = raw;
      }
    }

    if (resp.statusCode >= 200 && resp.statusCode < 300) {
      return decoded;
    }
    final errMsg =
        (decoded['error'] as String?) ?? 'AI request failed (${resp.statusCode})';
    final errCode = decoded['code'] as String?;
    throw AiApiException(resp.statusCode, errMsg, code: errCode);
  }

  Future<Map<String, dynamic>> askAiAssistant({
    required String prompt,
    required String role,
    required String languageCode,
    List<AiChatMessage> history = const [],
    String preferredProvider = 'auto',
    bool allowFallback = true,
    MedicineAiContext? medicineContext,
  }) async {
    final cleanPrompt = prompt.trim();
    final effectiveMessage = medicineContext != null
        ? '${medicineContext.toPromptPrefix()}\n$cleanPrompt'
        : cleanPrompt;
    final canCache = history.isEmpty &&
        preferredProvider == 'auto' &&
        medicineContext == null;
    final cacheKey = '$languageCode::$role::${cleanPrompt.toLowerCase()}';
    if (canCache && _assistantCache.containsKey(cacheKey)) {
      return {
        ..._assistantCache[cacheKey]!,
        'cached': true,
        'latencyMs': 0,
      };
    }

    final data = await _postJson('/ai-assistant', {
      'message': effectiveMessage,
      'role': role,
      'language': languageCode,
      'preferredProvider': preferredProvider,
      'allowFallback': allowFallback,
      'history': history
          .where((m) => !m.isError)
          .take(8)
          .map((m) => {'isUser': m.isUser, 'content': m.content})
          .toList(),
    });
    if (canCache && (data['reply'] as String? ?? '').isNotEmpty) {
      _assistantCache[cacheKey] = Map<String, dynamic>.from(data);
    }
    return data;
  }

  Future<List<DrugInteractionResult>> checkDrugInteractions({
    required List<String> medicines,
    required String languageCode,
  }) async {
    final normalizedKey = (medicines
            .map((m) => m.trim().toLowerCase())
            .where((m) => m.isNotEmpty)
            .toList()
          ..sort())
        .join('|');
    final cacheKey = '$languageCode::$normalizedKey';
    final cached = _interactionCache[cacheKey];
    if (cached != null) return cached;

    final data = await _postJson('/check-interactions', {
      'medicines': medicines,
      'language': languageCode,
    });
    final items = data['interactions'] as List<dynamic>? ?? const [];
    final disclaimer = (data['disclaimer'] as String?) ?? '';
    final provider = (data['provider'] as String?) ?? '';
    final model = (data['model'] as String?) ?? '';
    final parsed = items
        .whereType<Map<dynamic, dynamic>>()
        .map(
          (item) => DrugInteractionResult.fromMap({
            ...Map<String, dynamic>.from(item),
            'disclaimer': disclaimer,
            'provider': provider,
            'model': model,
          }),
        )
        .toList();
    _interactionCache[cacheKey] = parsed;
    return parsed;
  }

  Future<Map<String, dynamic>> analyzePrescriptionOcr({
    required Uint8List imageBytes,
    required String mimeType,
    required String languageCode,
    String preferredProvider = 'auto',
    bool allowFallback = true,
  }) {
    return _postJson(
      '/analyze-prescription',
      {
        'imageBase64': base64Encode(imageBytes),
        'mimeType': mimeType,
        'language': languageCode,
        'preferredProvider': preferredProvider,
        'allowFallback': allowFallback,
      },
      timeout: const Duration(seconds: 35),
    );
  }
}
