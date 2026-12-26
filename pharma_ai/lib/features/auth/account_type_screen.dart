import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/user_model.dart';
import '../../widgets/widgets.dart';
import 'auth_provider.dart';

/// Account Type selection screen (Pharmacist vs Patient).
class AccountTypeScreen extends StatelessWidget {
  const AccountTypeScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final auth = context.watch<AppAuthProvider>();

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () => auth.setPreAuthStep(PreAuthStep.onboarding),
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.chooseAccountType,
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: AppSpacing.lg),
              _RoleSelectionCard(
                title: l10n.pharmacist,
                subtitle: l10n.pharmacistSubtitle,
                icon: Icons.medical_services_rounded,
                selected: auth.selectedRole == UserRole.pharmacist,
                onTap: () => auth.setSelectedRole(UserRole.pharmacist),
              ),
              const SizedBox(height: AppSpacing.md),
              _RoleSelectionCard(
                title: l10n.patient,
                subtitle: l10n.patientSubtitle,
                icon: Icons.person_rounded,
                selected: auth.selectedRole == UserRole.patient,
                onTap: () => auth.setSelectedRole(UserRole.patient),
              ),
              const Spacer(),
              PharmaPrimaryButton(
                label: l10n.login,
                onPressed: () => auth.setPreAuthStep(PreAuthStep.login),
              ),
              const SizedBox(height: AppSpacing.sm),
              PharmaSecondaryButton(
                label: l10n.register,
                onPressed: () => auth.setPreAuthStep(PreAuthStep.register),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleSelectionCard extends StatelessWidget {
  const _RoleSelectionCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? AppColors.darkAccent : AppColors.primary;

    return PharmaGlassSurface(
      creamTint: selected,
      borderRadius: AppSpacing.radiusCardLg,
      padding: const EdgeInsets.all(AppSpacing.lg),
      onTap: onTap,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          CircleAvatar(
            radius: 28,
            backgroundColor: selected
                ? accent
                : accent.withValues(alpha: 0.14),
            child: Icon(
              icon,
              color: selected ? Colors.white : accent,
              size: 28,
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: AppSpacing.xxs + 2),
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
            color: selected ? accent : Theme.of(context).colorScheme.onSurfaceVariant,
          ),
        ],
      ),
    );
  }
}
