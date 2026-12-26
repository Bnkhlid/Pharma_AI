import 'dart:js_interop';

@JS('pharmaCanInstall')
external bool _pharmaCanInstall();

@JS('pharmaIsStandalone')
external bool _pharmaIsStandalone();

@JS('pharmaIsIos')
external bool _pharmaIsIos();

@JS('pharmaPromptInstall')
external JSPromise<JSString> _pharmaPromptInstall();

@JS('pharmaNotificationPermission')
external String _pharmaNotificationPermission();

@JS('pharmaRequestNotificationPermission')
external JSPromise<JSString> _pharmaRequestNotificationPermission();

@JS('pharmaShowWebNotification')
external bool _pharmaShowWebNotification(String title, String body);

/// Modern `dart:js_interop` bridge for PWA installation & browser notifications.
class WebPwaBridge {
  const WebPwaBridge._();

  static bool canInstall() {
    try {
      return _pharmaCanInstall();
    } catch (_) {
      return false;
    }
  }

  static bool isStandalone() {
    try {
      return _pharmaIsStandalone();
    } catch (_) {
      return false;
    }
  }

  static bool isIos() {
    try {
      return _pharmaIsIos();
    } catch (_) {
      return false;
    }
  }

  static Future<String> promptInstall() async {
    try {
      final res = await _pharmaPromptInstall().toDart;
      return res.toDart;
    } catch (_) {
      return 'unavailable';
    }
  }

  static String notificationPermission() {
    try {
      return _pharmaNotificationPermission();
    } catch (_) {
      return 'unsupported';
    }
  }

  static Future<String> requestNotificationPermission() async {
    try {
      final res = await _pharmaRequestNotificationPermission().toDart;
      return res.toDart;
    } catch (_) {
      return 'denied';
    }
  }

  static bool showNotification(String title, String body) {
    try {
      return _pharmaShowWebNotification(title, body);
    } catch (_) {
      return false;
    }
  }
}
