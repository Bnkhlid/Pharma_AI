import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../widgets/widgets.dart';
import '../auth/auth_provider.dart';

/// Branded Pharma AI Splash screen using the deep teal-blue surface.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer(const Duration(milliseconds: 1400), () {
      if (!mounted) return;
      final auth = context.read<AppAuthProvider>();
      final settings = context.read<AppSettingsProvider>();
      if (auth.preAuthStep == PreAuthStep.splash) {
        auth.setPreAuthStep(
          settings.onboardingDone ? PreAuthStep.login : PreAuthStep.language,
        );
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.xl),
            child: PharmaGlassSurface(
              useBlur: true,
              creamTint: true,
              borderRadius: AppSpacing.radiusCardLg,
              padding: const EdgeInsets.all(AppSpacing.xl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  PharmaCapsuleLogo(size: 88, onSurfaceDark: isDark),
                  const SizedBox(height: AppSpacing.lg),
                  Text(
                    l10n.appName,
                    style: Theme.of(context).textTheme.displaySmall?.copyWith(
                          color: isDark
                              ? AppColors.darkPrimaryText
                              : AppColors.primary,
                        ),
                  ),
                  const SizedBox(height: AppSpacing.lg),
                  SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.6,
                      color: isDark ? AppColors.darkAccent : AppColors.primary,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
