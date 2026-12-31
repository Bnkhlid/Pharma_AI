import 'dart:async';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'core/core.dart';
import 'widgets/widgets.dart';
import 'features/auth/auth_gate.dart';
import 'features/auth/auth_provider.dart';
import 'firebase_options.dart';
import 'services/auth_service.dart';
import 'services/firestore_service.dart';
import 'services/functions_service.dart';
import 'services/local_notification_service.dart';
import 'services/messaging_service.dart';
import 'services/offline_outbox_service.dart';
import 'services/performance_service.dart';
import 'services/remote_config_service.dart';
import 'services/storage_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );

  final performance = PerformanceService();
  final remoteConfig = RemoteConfigService();
  final localNotifications = LocalNotificationService();
  final outbox = OfflineOutboxService();

  // Wire Crashlytics & background FCM handler safely (skip on Web where older
  // iOS Safari < 16.4 lacks Web Push and can throw before runApp).
  if (!kIsWeb) {
    FlutterError.onError = (errorDetails) {
      FirebaseCrashlytics.instance.recordFlutterFatalError(errorDetails);
    };
    PlatformDispatcher.instance.onError = (error, stack) {
      FirebaseCrashlytics.instance.recordError(error, stack, fatal: true);
      return true;
    };
    FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
  }

  // Render first usable frame immediately; defer network & plugin init until after first frame.
  WidgetsBinding.instance.addPostFrameCallback((_) {
    unawaited(() async {
      final startupTrace = await performance.startTrace('app_startup');
      try {
        await remoteConfig.initialize();
      } catch (_) {}
      try {
        await localNotifications.initialize();
      } catch (_) {}
      await performance.stopTrace(startupTrace);
    }());
  });

  runApp(
    PharmaAiApp(
      localNotificationService: localNotifications,
      remoteConfigService: remoteConfig,
      performanceService: performance,
      outboxService: outbox,
    ),
  );
}

class PharmaAiApp extends StatelessWidget {
  const PharmaAiApp({
    super.key,
    required this.localNotificationService,
    required this.remoteConfigService,
    required this.performanceService,
    required this.outboxService,
  });

  final LocalNotificationService localNotificationService;
  final RemoteConfigService remoteConfigService;
  final PerformanceService performanceService;
  final OfflineOutboxService outboxService;

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider(create: (_) => AppSettingsProvider()),
        ChangeNotifierProvider.value(value: remoteConfigService),
        ChangeNotifierProvider.value(value: outboxService),
        Provider.value(value: performanceService),
        Provider(
          create: (_) => FirestoreService(outbox: outboxService),
        ),
        Provider(
          create: (context) => AuthService(
            firestoreService: context.read<FirestoreService>(),
          ),
        ),
        Provider(
          create: (context) => StorageService(
            remoteConfig: context.read<RemoteConfigService>(),
          ),
        ),
        Provider.value(value: localNotificationService),
        Provider(
          create: (context) => MessagingService(
            firestoreService: context.read<FirestoreService>(),
            localNotificationService: context.read<LocalNotificationService>(),
          ),
          dispose: (_, service) => service.dispose(),
        ),
        Provider(
          create: (context) => FunctionsService(
            remoteConfig: context.read<RemoteConfigService>(),
          ),
        ),
        ChangeNotifierProvider(
          create: (context) => AppAuthProvider(
            authService: context.read<AuthService>(),
            firestoreService: context.read<FirestoreService>(),
            messagingService: context.read<MessagingService>(),
            outboxService: context.read<OfflineOutboxService>(),
          ),
        ),
      ],
      child: Consumer<AppSettingsProvider>(
        builder: (context, settings, _) {
          return MaterialApp(
            title: AppConstants.appName,
            debugShowCheckedModeBanner: false,
            locale: settings.locale,
            supportedLocales: AppLocalizations.supportedLocales,
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            themeMode: settings.themeMode,
            theme: AppTheme.light(settings.locale),
            darkTheme: AppTheme.dark(settings.locale),
            builder: (context, child) => PharmaGlassBackdrop(
              child: child ?? const SizedBox.shrink(),
            ),
            home: const AuthGate(),
          );
        },
      ),
    );
  }
}
