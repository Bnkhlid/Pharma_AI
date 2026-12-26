import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;

/// Temporary placeholder until `flutterfire configure` generates real options
/// against the user's "Pharma AI" Firebase project.
class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) {
      return web;
    }
    switch (defaultTargetPlatform) {
      case TargetPlatform.android:
        return android;
      case TargetPlatform.iOS:
        return ios;
      case TargetPlatform.macOS:
        return macos;
      case TargetPlatform.windows:
        return windows;
      case TargetPlatform.linux:
        throw UnsupportedError(
          'DefaultFirebaseOptions have not been configured for linux - '
          'run flutterfire configure again.',
        );
      default:
        throw UnsupportedError(
          'DefaultFirebaseOptions are not supported for this platform.',
        );
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyCsOeHExRi7HHyeQpAHCgyTRBmM4aDycNU',
    appId: '1:856414980003:web:64b989cc20627b0415fc16',
    messagingSenderId: '856414980003',
    projectId: 'pharma-ai-7595a',
    authDomain: 'pharma-ai-7595a.firebaseapp.com',
    storageBucket: 'pharma-ai-7595a.firebasestorage.app',
    measurementId: 'G-X33WCBP35D',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyCFZvAxzsT0TsjvpRsWpsqTZSxo6EH7gxc',
    appId: '1:856414980003:android:31cce940807c1c2215fc16',
    messagingSenderId: '856414980003',
    projectId: 'pharma-ai-7595a',
    storageBucket: 'pharma-ai-7595a.firebasestorage.app',
  );
  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyCbDSFH8CbaGsPn7pN4Zcf0XSYj6_GKC70',
    appId: '1:856414980003:ios:879a79ed6671c76c15fc16',
    messagingSenderId: '856414980003',
    projectId: 'pharma-ai-7595a',
    storageBucket: 'pharma-ai-7595a.firebasestorage.app',
    iosBundleId: 'com.pharmaai.pharmaAi',
  );
  static const FirebaseOptions macos = FirebaseOptions(
    apiKey: 'PENDING_FLUTTERFIRE_CONFIGURE',
    appId: 'PENDING_FLUTTERFIRE_CONFIGURE',
    messagingSenderId: 'PENDING_FLUTTERFIRE_CONFIGURE',
    projectId: 'pharma-ai-pending',
  );

  static const FirebaseOptions windows = FirebaseOptions(
    apiKey: 'PENDING_FLUTTERFIRE_CONFIGURE',
    appId: 'PENDING_FLUTTERFIRE_CONFIGURE',
    messagingSenderId: 'PENDING_FLUTTERFIRE_CONFIGURE',
    projectId: 'pharma-ai-pending',
  );
}
