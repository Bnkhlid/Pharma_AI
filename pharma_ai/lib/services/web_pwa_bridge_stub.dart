/// No-op stub on Android/iOS/desktop/tests.
class WebPwaBridge {
  const WebPwaBridge._();

  static bool canInstall() => false;
  static bool isStandalone() => false;
  static bool isIos() => false;

  static Future<String> promptInstall() async => 'unavailable';

  static String notificationPermission() => 'unsupported';

  static Future<String> requestNotificationPermission() async => 'unsupported';

  static bool showNotification(String title, String body) => false;
}
