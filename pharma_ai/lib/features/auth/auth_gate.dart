import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../services/remote_config_service.dart';
import '../../widgets/widgets.dart';
import '../onboarding/language_selection_screen.dart';
import '../onboarding/onboarding_screen.dart';
import '../onboarding/splash_screen.dart';
import '../patient/patient_shell.dart';
import '../pharmacist/pharmacist_shell.dart';
import 'account_type_screen.dart';
import 'auth_provider.dart';
import 'forgot_password_screen.dart';
import 'login_screen.dart';
import 'profile_setup_screen.dart';
import 'verify_email_screen.dart';
import 'register_screen.dart';

/// Strict auth & onboarding gate: no user may enter Pharmacist or Patient shells
/// without registering, logging in, and completing profile setup.
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    final remoteConfig = context.watch<RemoteConfigService>();
    if (remoteConfig.maintenanceMode) {
      return Scaffold(
        body: PharmaEmptyView(
          icon: Icons.build_circle_outlined,
          title: 'Scheduled Maintenance',
          subtitle:
              'Pharma AI is currently undergoing maintenance. Please check back shortly.',
          actionLabel: 'Retry',
          onAction: remoteConfig.refresh,
        ),
      );
    }

    final auth = context.watch<AppAuthProvider>();

    if (auth.isLoadingProfile) {
      return const Scaffold(body: PharmaLoadingView());
    }

    final firebaseUser = auth.firebaseUser;
    final appUser = auth.appUser;

    if (firebaseUser != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          context.read<AppSettingsProvider>().markOnboardingDone();
        }
      });
    }

    if (firebaseUser == null) {
      return switch (auth.preAuthStep) {
        PreAuthStep.splash => const SplashScreen(),
        PreAuthStep.language => const LanguageSelectionScreen(),
        PreAuthStep.onboarding => const OnboardingScreen(),
        PreAuthStep.accountType => const AccountTypeScreen(),
        PreAuthStep.login => const LoginScreen(),
        PreAuthStep.register => const RegisterScreen(),
        PreAuthStep.forgotPassword => const ForgotPasswordScreen(),
      };
    }

    if (auth.needsEmailVerification) return const VerifyEmailScreen();

    if (appUser == null || !appUser.profileCompleted) {
      return const ProfileSetupScreen();
    }

    return appUser.isPharmacist
        ? const PharmacistShell()
        : const PatientShell();
  }
}
