import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../widgets/widgets.dart';
import '../auth/auth_provider.dart';

/// Language Selection screen supporting live English (LTR) and Arabic (RTL).
class LanguageSelectionScreen extends StatelessWidget {
  const LanguageSelectionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final settings = context.watch<AppSettingsProvider>();

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: AppSpacing.xl),
              PharmaGlassSurface(
                useBlur: true,
                creamTint: true,
                borderRadius: AppSpacing.radiusCardLg,
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(
                      Icons.translate_rounded,
                      color: Theme.of(context).colorScheme.primary,
                      size: 36,
                    ),
                    const SizedBox(height: AppSpacing.md),
                    Text(
                      l10n.chooseLanguage,
                      style: Theme.of(context).textTheme.headlineMedium,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.xl),
              _LanguageOptionCard(
                title: l10n.english,
                subtitle: 'Left-to-Right • Inter',
                flagLabel: 'EN',
                selected: !settings.isArabic,
                onTap: () => settings.setLanguageCode('en'),
              ),
              const SizedBox(height: AppSpacing.md),
              _LanguageOptionCard(
                title: l10n.arabic,
                subtitle: 'من اليمين إلى اليسار • IBM Plex Sans Arabic',
                flagLabel: 'AR',
                selected: settings.isArabic,
                onTap: () => settings.setLanguageCode('ar'),
              ),
              const Spacer(),
              PharmaPrimaryButton(
                label: l10n.continueText,
                onPressed: () {
                  context
                      .read<AppAuthProvider>()
                      .setPreAuthStep(PreAuthStep.onboarding);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LanguageOptionCard extends StatelessWidget {
  const _LanguageOptionCard({
    required this.title,
    required this.subtitle,
    required this.flagLabel,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final String flagLabel;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? AppColors.darkAccent : AppColors.deepTealSurface;

    return Material(
      color: selected
          ? accent.withValues(alpha: isDark ? 0.2 : 0.08)
          : Theme.of(context).colorScheme.surface,
      borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
        child: Container(
          padding: const EdgeInsets.all(AppSpacing.lg),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
            border: Border.all(
              color: selected
                  ? accent
                  : Theme.of(context).colorScheme.outline,
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: accent,
                foregroundColor:
                    isDark ? AppColors.darkBackground : Colors.white,
                child: Text(
                  flagLabel,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: AppSpacing.xxs),
                    Text(
                      subtitle,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ],
                ),
              ),
              Icon(
                selected
                    ? Icons.check_circle_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected
                    ? accent
                    : Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
