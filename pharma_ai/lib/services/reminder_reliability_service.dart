import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Enum of live Android reminder reliability requirements.
enum ReliabilityStep {
  notifications,
  exactAlarms,
  battery,
  alarmChannel,
  autoStart,
}

/// Snapshot of live Android system state for medication alarm reliability.
/// Always read fresh from the OS — never persisted where it could go stale.
class ReminderReliabilityStatus {
  const ReminderReliabilityStatus({
    required this.notificationsEnabled,
    required this.exactAlarmsAllowed,
    required this.batteryUnrestricted,
    required this.alarmChannelHealthy,
    this.pushChannelHealthy = true,
    this.channelExists = true,
    this.alarmChannelImportance = 4,
    this.manufacturer = '',
    this.brand = '',
    this.sdkInt = 34,
    this.supported = true,
  });

  factory ReminderReliabilityStatus.unsupported() {
    return const ReminderReliabilityStatus(
      notificationsEnabled: true,
      exactAlarmsAllowed: true,
      batteryUnrestricted: true,
      alarmChannelHealthy: true,
      channelExists: true,
      alarmChannelImportance: 4,
      supported: false,
    );
  }

  factory ReminderReliabilityStatus.fromMap(Map<Object?, Object?> map) {
    final mfr = (map['manufacturer'] as String? ?? '').toLowerCase();
    final brand = (map['brand'] as String? ?? '').toLowerCase();
    return ReminderReliabilityStatus(
      notificationsEnabled: map['notificationsEnabled'] as bool? ?? false,
      exactAlarmsAllowed: map['exactAlarmsAllowed'] as bool? ?? false,
      batteryUnrestricted: map['batteryUnrestricted'] as bool? ?? false,
      channelExists: map['channelExists'] as bool? ?? false,
      alarmChannelImportance: map['alarmChannelImportance'] as int? ?? -1,
      alarmChannelHealthy: map['alarmChannelHealthy'] as bool? ?? false,
      pushChannelHealthy: map['pushChannelHealthy'] as bool? ?? true,
      manufacturer: mfr,
      brand: brand,
      sdkInt: map['sdkInt'] as int? ?? 0,
      supported: true,
    );
  }

  final bool notificationsEnabled;
  final bool exactAlarmsAllowed;
  final bool batteryUnrestricted;
  final bool channelExists;
  final int alarmChannelImportance;
  final bool alarmChannelHealthy;
  final bool pushChannelHealthy;
  final String manufacturer;
  final String brand;
  final int sdkInt;
  final bool supported;

  /// Core OS checks that can be verified programmatically without relying on
  /// proprietary OEM APIs.
  bool get isAllCoreGreen =>
      notificationsEnabled &&
      exactAlarmsAllowed &&
      batteryUnrestricted &&
      alarmChannelHealthy;

  /// Ordered list of missing core steps that the one-tap setup walks through.
  List<ReliabilityStep> get missingCoreSteps {
    final steps = <ReliabilityStep>[];
    if (!notificationsEnabled) steps.add(ReliabilityStep.notifications);
    if (!exactAlarmsAllowed) steps.add(ReliabilityStep.exactAlarms);
    if (!batteryUnrestricted) steps.add(ReliabilityStep.battery);
    if (!alarmChannelHealthy) steps.add(ReliabilityStep.alarmChannel);
    return steps;
  }

  /// True when the user lowered the alarm channel importance below HIGH.
  bool get isChannelDowngraded => channelExists && !alarmChannelHealthy;

  /// True on Transsion devices (Infinix / Tecno / Itel).
  bool get isTranssion =>
      manufacturer.contains('infinix') ||
      manufacturer.contains('tecno') ||
      manufacturer.contains('itel') ||
      manufacturer.contains('transsion') ||
      brand.contains('infinix') ||
      brand.contains('tecno');

  bool get isXiaomi =>
      manufacturer.contains('xiaomi') ||
      manufacturer.contains('redmi') ||
      manufacturer.contains('poco');

  bool get isOppoGroup =>
      manufacturer.contains('oppo') ||
      manufacturer.contains('realme') ||
      manufacturer.contains('oneplus');

  bool get isVivo =>
      manufacturer.contains('vivo') || manufacturer.contains('iqoo');

  bool get isHuaweiGroup =>
      manufacturer.contains('huawei') || manufacturer.contains('honor');

  bool get isSamsung => manufacturer.contains('samsung');

  /// Whether this device manufacturer typically enforces background auto-start
  /// restrictions that require a quick manual check.
  bool get hasOemAutoStartRestrictions =>
      isTranssion || isXiaomi || isOppoGroup || isVivo || isHuaweiGroup || isSamsung;

  /// Plain, patient-friendly manual auto-start steps tailored to the brand.
  String oemManualSteps({required bool isArabic}) {
    if (isTranssion) {
      return isArabic
          ? 'افتح تطبيق Phone Master ← إدارة التطبيقات أو التشغيل التلقائي ← فعّل Pharma AI.'
          : 'Open Phone Master → App Management or Auto-start Management → enable Pharma AI.';
    }
    if (isXiaomi) {
      return isArabic
          ? 'افتح الإعدادات ← التطبيقات ← إدارة التطبيقات ← Pharma AI ← فعّل التشغيل التلقائي.'
          : 'Open Settings → Apps → Manage apps → Pharma AI → turn on Autostart.';
    }
    if (isOppoGroup) {
      return isArabic
          ? 'افتح الإعدادات ← التطبيقات ← التشغيل التلقائي ← اسمح لتطبيق Pharma AI.'
          : 'Open Settings → Apps → Auto-launch → allow Pharma AI.';
    }
    if (isVivo) {
      return isArabic
          ? 'افتح الإعدادات ← البطارية / الخلفية ← اسمح بالتشغيل التلقائي لتطبيق Pharma AI.'
          : 'Open Settings → Battery / Background power → allow auto-start for Pharma AI.';
    }
    if (isHuaweiGroup) {
      return isArabic
          ? 'افتح الإعدادات ← البطارية ← تشغيل التطبيقات ← اضبط Pharma AI يدويًا وفعّل الخيارات الثلاثة.'
          : 'Open Settings → Battery → App launch → manage Pharma AI manually and enable all three toggles.';
    }
    if (isSamsung) {
      return isArabic
          ? 'افتح معلومات التطبيق ← البطارية ← اختر "غير مقيد" (Unrestricted) وتأكد أنه ليس ضمن التطبيقات النائمة.'
          : 'Open App info → Battery → choose Unrestricted and ensure it is not in Sleeping apps.';
    }
    return isArabic
        ? 'افتح معلومات التطبيق ← البطارية ← اختر "غير مقيد"، واسمح بالتشغيل في الخلفية.'
        : 'Open App info → Battery → choose Unrestricted and allow background activity.';
  }
}

class AutoStartLaunchResult {
  const AutoStartLaunchResult({
    required this.openedOem,
    required this.manufacturer,
  });

  final bool openedOem;
  final String manufacturer;
}

/// Thin wrapper over the native Android `MethodChannel` for live reminder
/// reliability checks and deep-links to system settings screens.
class ReminderReliabilityService {
  static const MethodChannel _channel =
      MethodChannel('com.pharmaai.pharma_ai/reliability');

  static Future<ReminderReliabilityStatus> getStatus() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return ReminderReliabilityStatus.unsupported();
    }
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>('getStatus');
      if (raw == null) return ReminderReliabilityStatus.unsupported();
      return ReminderReliabilityStatus.fromMap(raw);
    } on PlatformException {
      return ReminderReliabilityStatus.unsupported();
    } on MissingPluginException {
      return ReminderReliabilityStatus.unsupported();
    }
  }

  static Future<bool> openNotificationSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return (await _channel.invokeMethod<bool>('openNotificationSettings')) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openExactAlarmSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return (await _channel.invokeMethod<bool>('openExactAlarmSettings')) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> requestBatteryExemption() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return (await _channel.invokeMethod<bool>('requestBatteryExemption')) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openBatterySettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return (await _channel.invokeMethod<bool>('openBatterySettings')) ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<AutoStartLaunchResult> openAutoStartSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const AutoStartLaunchResult(openedOem: false, manufacturer: '');
    }
    try {
      final raw = await _channel
          .invokeMapMethod<Object?, Object?>('openAutoStartSettings');
      return AutoStartLaunchResult(
        openedOem: raw?['openedOem'] as bool? ?? false,
        manufacturer: raw?['manufacturer'] as String? ?? '',
      );
    } catch (_) {
      return const AutoStartLaunchResult(openedOem: false, manufacturer: '');
    }
  }

  static Future<bool> openAlarmChannelSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return (await _channel.invokeMethod<bool>('openAlarmChannelSettings')) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openPushChannelSettings() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return (await _channel.invokeMethod<bool>('openPushChannelSettings')) ??
          false;
    } catch (_) {
      return false;
    }
  }

  static Future<bool> openAppDetails() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return false;
    try {
      return (await _channel.invokeMethod<bool>('openAppDetails')) ?? false;
    } catch (_) {
      return false;
    }
  }
}
