import 'dart:async';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'firestore_service.dart';
import 'local_notification_service.dart';

/// Top-level background FCM handler required by `firebase_messaging`.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // Handled by Firebase SDK / system tray when app is backgrounded or terminated.
}

/// Firebase Cloud Messaging service for medication and refill reminders.
/// Stores FCM token / FID in `users/{uid}.fcmTokens` and displays foreground pushes
/// via [LocalNotificationService] while keeping local reminders independent.
/// Safe on older iOS Safari (<16.4) where Web Push APIs are unsupported.
class MessagingService {
  MessagingService({
    FirebaseMessaging? messaging,
    FirestoreService? firestoreService,
    LocalNotificationService? localNotificationService,
  })  : _messagingOverride = messaging,
        _firestoreService = firestoreService ?? FirestoreService(),
        _localNotifications =
            localNotificationService ?? LocalNotificationService();

  final FirebaseMessaging? _messagingOverride;
  FirebaseMessaging? _messagingInstance;
  final FirestoreService _firestoreService;
  final LocalNotificationService _localNotifications;
  StreamSubscription<RemoteMessage>? _foregroundSub;
  StreamSubscription<String>? _regSub;
  String? _syncedUid;
  String? _syncedFid;
  Set<String> _knownServerTokens = const <String>{};

  Future<FirebaseMessaging?> _resolveMessaging() async {
    if (_messagingOverride != null) return _messagingOverride;
    if (_messagingInstance != null) return _messagingInstance;
    try {
      if (kIsWeb) {
        final supported = await FirebaseMessaging.instance.isSupported();
        if (!supported) return null;
      }
      _messagingInstance = FirebaseMessaging.instance;
      return _messagingInstance;
    } catch (_) {
      return null;
    }
  }

  Stream<RemoteMessage> get onForegroundMessage =>
      FirebaseMessaging.onMessage;

  Stream<RemoteMessage> get onMessageOpenedApp =>
      FirebaseMessaging.onMessageOpenedApp;

  Future<NotificationSettings?> requestPermission() async {
    final msg = await _resolveMessaging();
    if (msg == null) return null;
    return msg.requestPermission(
      alert: true,
      badge: true,
      sound: true,
    );
  }

  Future<void> listenForegroundMessages() async {
    final msg = await _resolveMessaging();
    if (msg == null) return;
    _foregroundSub ??= FirebaseMessaging.onMessage.listen((message) {
      final title = message.notification?.title ?? 'Pharma AI';
      final body = message.notification?.body ?? '';
      if (body.isNotEmpty) {
        _localNotifications.showForegroundNotification(title: title, body: body);
      }
    });
  }

  Future<void> syncTokenForUser(
    String uid, {
    List<String> existingTokens = const [],
  }) async {
    try {
      final msg = await _resolveMessaging();
      if (msg == null) return;
      await listenForegroundMessages();
      _syncedUid = uid;
      _knownServerTokens = existingTokens.toSet();
      await requestPermission();
      _regSub ??= msg.onRegistered.listen((fid) {
        final targetUid = _syncedUid;
        if (targetUid == null || targetUid.isEmpty || fid.isEmpty) return;
        if (_syncedFid == fid || _knownServerTokens.contains(fid)) return;
        _syncedFid = fid;
        _knownServerTokens = {..._knownServerTokens, fid};
        _firestoreService.registerFcmToken(targetUid, fid);
      });
      await msg.register();
    } catch (_) {
      // On Web or devices without push/VAPID setup, keep app flow unblocked.
      if (!kIsWeb) rethrow;
    }
  }

  void dispose() {
    _foregroundSub?.cancel();
    _regSub?.cancel();
  }
}
