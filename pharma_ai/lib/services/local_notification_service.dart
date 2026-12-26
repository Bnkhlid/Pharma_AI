import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest_all.dart' as tz_data;
import 'package:timezone/timezone.dart' as tz;

import '../models/reminder_model.dart';

const String _alarmChannelId = 'pharma_ai_alarm_v3';

NotificationDetails _buildAlarmDetails({bool isArabic = false}) {
  return NotificationDetails(
    android: AndroidNotificationDetails(
      _alarmChannelId,
      'Medication Alarms',
      channelDescription: 'Loud alarm-style daily medication reminders',
      importance: Importance.max,
      priority: Priority.max,
      category: AndroidNotificationCategory.alarm,
      audioAttributesUsage: AudioAttributesUsage.alarm,
      sound: const UriAndroidNotificationSound('content://settings/system/alarm_alert'),
      playSound: true,
      enableVibration: true,
      visibility: NotificationVisibility.public,
      actions: <AndroidNotificationAction>[
        AndroidNotificationAction(
          'mark_taken',
          isArabic ? 'تم التناول' : 'Mark Taken',
          showsUserInterface: true,
          cancelNotification: true,
        ),
        AndroidNotificationAction(
          'snooze_10',
          isArabic ? 'غفوة 10 دقائق' : 'Snooze 10 min',
          showsUserInterface: false,
          cancelNotification: true,
        ),
      ],
    ),
    iOS: const DarwinNotificationDetails(
      presentSound: true,
      presentAlert: true,
      interruptionLevel: InterruptionLevel.timeSensitive,
    ),
  );
}

/// Top-level background handler for notification action buttons (`Snooze 10 min`).
@pragma('vm:entry-point')
Future<void> pharmaNotificationBackgroundHandler(
  NotificationResponse response,
) async {
  if (kIsWeb) return;
  if (response.actionId == 'snooze_10') {
    LocalNotificationService.configureLocalTimeZone();
    final plugin = FlutterLocalNotificationsPlugin();
    const initSettings = InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(),
    );
    await plugin.initialize(settings: initSettings);
    final payload = response.payload ?? '';
    final isAr = payload.startsWith('ar|');
    final parts = payload.split('|');
    final medName = parts.length > 1 && parts[1].isNotEmpty ? parts[1] : 'Medicine';
    final dosage = parts.length > 2 ? parts[2] : '';

    final scheduled = tz.TZDateTime.now(tz.local).add(const Duration(minutes: 10));
    final snoozeId = (response.id ?? 1000) + 500000;
    await plugin.zonedSchedule(
      id: snoozeId,
      title: isAr ? 'ميعاد الدوا (غفوة): $medName' : 'Medication Snooze: $medName',
      body: dosage.isNotEmpty
          ? (isAr ? '\u2066$dosage\u2069 • تذكير مؤجل 10 دقائق' : '\u2066$dosage\u2069 • Snoozed 10 min')
          : (isAr ? 'تذكير مؤجل 10 دقائق' : 'Snoozed 10 min'),
      scheduledDate: scheduled,
      notificationDetails: _buildAlarmDetails(isArabic: isAr),
      androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
      payload: payload,
    );
  }
}

/// Schedules and cancels medication reminders using exact OS AlarmManager alarms.
/// Alarms survive backgrounding / recents swipe and reboot (`ScheduledNotificationBootReceiver`).
class LocalNotificationService {
  LocalNotificationService({FlutterLocalNotificationsPlugin? plugin})
      : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;
  bool _initialized = false;
  bool _tzInitialized = false;

  /// Configures [tz.local] from the device's wall-clock timezone offset so
  /// scheduled notifications fire at the exact local time instead of UTC.
  static String configureLocalTimeZone() {
    tz_data.initializeTimeZones();
    final now = DateTime.now();
    final targetOffset = now.timeZoneOffset;
    final tzName = now.timeZoneName.toLowerCase();

    if (tzName.contains('eet') ||
        tzName.contains('cairo') ||
        tzName.contains('egypt')) {
      try {
        final cairo = tz.getLocation('Africa/Cairo');
        if (cairo.timeZone(now.millisecondsSinceEpoch).offset == targetOffset) {
          tz.setLocalLocation(cairo);
          return cairo.name;
        }
      } catch (_) {}
    }

    tz.Location? matched;
    for (final loc in tz.timeZoneDatabase.locations.values) {
      if (loc.timeZone(now.millisecondsSinceEpoch).offset == targetOffset) {
        if (loc.name == 'Africa/Cairo' || loc.name.startsWith('Etc/')) {
          matched = loc;
          if (loc.name == 'Africa/Cairo') break;
        } else {
          matched ??= loc;
        }
      }
    }

    if (matched != null) {
      tz.setLocalLocation(matched);
      return matched.name;
    }
    return tz.local.name;
  }

  Future<void> initialize() async {
    if (!_tzInitialized) {
      final resolvedTz = configureLocalTimeZone();
      _tzInitialized = true;
      debugPrint(
        '[LocalNotifs] Timezone initialized: $resolvedTz (deviceOffset=${DateTime.now().timeZoneOffset})',
      );
    }
    if (_initialized || kIsWeb) return;

    const androidSettings =
        AndroidInitializationSettings('@mipmap/ic_launcher');
    const darwinSettings = DarwinInitializationSettings();
    const initSettings = InitializationSettings(
      android: androidSettings,
      iOS: darwinSettings,
    );
    await _plugin.initialize(
      settings: initSettings,
      onDidReceiveBackgroundNotificationResponse:
          pharmaNotificationBackgroundHandler,
      onDidReceiveNotificationResponse: (resp) {
        if (resp.actionId == 'snooze_10') {
          pharmaNotificationBackgroundHandler(resp);
        }
      },
    );

    if (defaultTargetPlatform == TargetPlatform.android) {
      final androidImpl = _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();
      final notifGranted = await androidImpl?.requestNotificationsPermission();
      final exactAllowed = await androidImpl?.canScheduleExactNotifications();
      debugPrint(
        '[LocalNotifs] Android permissions: postNotif=$notifGranted, canExact=$exactAllowed',
      );
      if (exactAllowed == false) {
        final requested = await androidImpl?.requestExactAlarmsPermission();
        debugPrint('[LocalNotifs] requestExactAlarmsPermission => $requested');
      }
      // Eagerly register high-importance push channel so FCM Console messages
      // pop up as heads-up banners even when the app is closed.
      await androidImpl?.createNotificationChannel(
        const AndroidNotificationChannel(
          'pharma_ai_push',
          'Pharma AI Alerts',
          description: 'High-priority alerts and announcements from Pharma AI',
          importance: Importance.max,
          playSound: true,
          enableVibration: true,
        ),
      );
    }
    _initialized = true;
  }

  Future<void> ensureAlarmChannel() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    await initialize();
    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidImpl?.createNotificationChannel(
      const AndroidNotificationChannel(
        _alarmChannelId,
        'Medication Alarms',
        description: 'Loud alarm-style daily medication reminders',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
        audioAttributesUsage: AudioAttributesUsage.alarm,
        sound: UriAndroidNotificationSound('content://settings/system/alarm_alert'),
      ),
    );
  }

  Future<void> ensurePushChannel() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
    await initialize();
    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    await androidImpl?.createNotificationChannel(
      const AndroidNotificationChannel(
        'pharma_ai_push',
        'Pharma AI Alerts',
        description: 'High-priority alerts and announcements from Pharma AI',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
      ),
    );
  }

  Future<bool> requestNotificationPermission() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    await initialize();
    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final granted = await androidImpl?.requestNotificationsPermission();
    debugPrint('[LocalNotifs] requestNotificationsPermission => $granted');
    return granted ?? false;
  }

  Future<bool> canScheduleExactAlarms() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    await initialize();
    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    return (await androidImpl?.canScheduleExactNotifications()) ?? true;
  }

  Future<bool> requestExactAlarmPermission() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return true;
    await initialize();
    final androidImpl = _plugin.resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin>();
    final res = await androidImpl?.requestExactAlarmsPermission();
    final canExact = await androidImpl?.canScheduleExactNotifications();
    debugPrint(
      '[LocalNotifs] requestExactAlarmPermission res=$res canExact=$canExact',
    );
    return canExact ?? res ?? false;
  }

  Future<List<PendingNotificationRequest>> getPendingNotifications() async {
    if (kIsWeb) return const [];
    await initialize();
    return _plugin.pendingNotificationRequests();
  }

  int notificationIdFor(String reminderId, int slotIndex) {
    final hash = reminderId.hashCode & 0x0FFFFFFF;
    return (hash * 10) + (slotIndex % 10);
  }

  Future<void> syncReminder(
    MedicationReminder reminder, {
    bool isArabic = false,
  }) async {
    if (kIsWeb) return;
    await initialize();
    await cancelReminder(reminder.id, slotCount: 6);
    if (!reminder.isEnabled) {
      await _logPending('after-disable(${reminder.id})');
      return;
    }

    final exactAllowed = await canScheduleExactAlarms();
    final mode = exactAllowed
        ? AndroidScheduleMode.exactAllowWhileIdle
        : AndroidScheduleMode.inexactAllowWhileIdle;
    final details = _buildAlarmDetails(isArabic: isArabic);

    for (var i = 0; i < reminder.scheduledTimes.length; i++) {
      final hhmm = reminder.scheduledTimes[i];
      final parts = hhmm.split(':');
      final hour = parts.isNotEmpty ? (int.tryParse(parts[0]) ?? 8) : 8;
      final minute = parts.length > 1 ? (int.tryParse(parts[1]) ?? 0) : 0;

      final now = tz.TZDateTime.now(tz.local);
      var scheduled = tz.TZDateTime(
        tz.local,
        now.year,
        now.month,
        now.day,
        hour,
        minute,
      );
      if (scheduled.isBefore(now)) {
        scheduled = scheduled.add(const Duration(days: 1));
      }

      final id = notificationIdFor(reminder.id, i);
      final title = isArabic
          ? 'ميعاد الدوا: ${reminder.medicineName}'
          : 'Medication Time: ${reminder.medicineName}';
      final body = reminder.dosage.isNotEmpty
          ? (isArabic
              ? '\u2066${reminder.dosage}\u2069 • الساعة \u2066$hhmm\u2069'
              : '\u2066${reminder.dosage}\u2069 • at \u2066$hhmm\u2069')
          : (isArabic
              ? 'موعد الجرعة: الساعة \u2066$hhmm\u2069'
              : 'Scheduled dose at \u2066$hhmm\u2069');
      final payload =
          '${isArabic ? 'ar' : 'en'}|${reminder.medicineName}|${reminder.dosage}|${reminder.id}';

      debugPrint(
        '[LocalNotifs] Scheduling id=$id med="${reminder.medicineName}" at=${scheduled.toIso8601String()} tz=${tz.local.name} mode=$mode',
      );
      await _plugin.zonedSchedule(
        id: id,
        title: title,
        body: body,
        scheduledDate: scheduled,
        notificationDetails: details,
        androidScheduleMode: mode,
        matchDateTimeComponents: DateTimeComponents.time,
        payload: payload,
      );
    }

    await _logPending('after-sync(${reminder.id})');
  }

  Future<void> cancelReminder(String reminderId, {int slotCount = 6}) async {
    if (kIsWeb) return;
    for (var i = 0; i < slotCount; i++) {
      await _plugin.cancel(id: notificationIdFor(reminderId, i));
    }
    debugPrint('[LocalNotifs] Cancelled slots for reminder=$reminderId');
  }

  /// Cancels any scheduled OS alarm whose reminder or medication no longer exists
  /// (or is disabled). Returns the number of orphan alarms cancelled.
  Future<int> reconcileReminders(
    List<MedicationReminder> activeReminders, {
    Set<String>? validMedicationIds,
  }) async {
    if (kIsWeb) return 0;
    await initialize();
    final validIds = <int>{};
    for (final r in activeReminders) {
      if (!r.isEnabled) continue;
      if (validMedicationIds != null &&
          r.medicationId.isNotEmpty &&
          !validMedicationIds.contains(r.medicationId)) {
        continue;
      }
      for (var i = 0; i < r.scheduledTimes.length; i++) {
        final id = notificationIdFor(r.id, i);
        validIds.add(id);
        validIds.add(id + 500000); // Active snooze derived from a valid reminder.
      }
    }

    final pending = await _plugin.pendingNotificationRequests();
    final orphanIds = <String>[];
    for (final req in pending) {
      if (!validIds.contains(req.id)) {
        await _plugin.cancel(id: req.id);
        orphanIds.add('${req.id}:${req.title}');
      }
    }
    debugPrint(
      '[LocalNotifs] Reconciled: cancelled=${orphanIds.length} kept=${pending.length - orphanIds.length} orphanIds=$orphanIds',
    );
    return orphanIds.length;
  }

  Future<void> _logPending(String contextLabel) async {
    try {
      final pending = await _plugin.pendingNotificationRequests();
      debugPrint(
        '[LocalNotifs] Pending ($contextLabel): count=${pending.length} ids=${pending.map((p) => '${p.id}:${p.title}').toList()}',
      );
    } catch (e) {
      debugPrint('[LocalNotifs] Pending query error ($contextLabel): $e');
    }
  }

  Future<void> showForegroundNotification({
    required String title,
    required String body,
  }) async {
    if (kIsWeb) return;
    await initialize();
    const details = NotificationDetails(
      android: AndroidNotificationDetails(
        'pharma_ai_push',
        'Pharma AI Alerts',
        channelDescription: 'Push notifications from Pharma AI',
        importance: Importance.max,
        priority: Priority.max,
        playSound: true,
      ),
      iOS: DarwinNotificationDetails(),
    );
    await _plugin.show(
      id: DateTime.now().millisecondsSinceEpoch & 0x7FFFFFFF,
      title: title,
      body: body,
      notificationDetails: details,
    );
  }
}
