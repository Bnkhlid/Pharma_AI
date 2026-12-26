import 'package:firebase_crashlytics/firebase_crashlytics.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/user_model.dart';
import '../../widgets/widgets.dart';
import '../auth/auth_provider.dart';
import '../history/saved_history_hub_screen.dart';
import '../notifications/notifications_screen.dart';
import '../patient/my_pharmacist_screen.dart';

/// Shared Profile tab for Pharmacist and Patient with Dark Mode, Language RTL/LTR,
/// Notifications link, and Sign Out.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final auth = context.watch<AppAuthProvider>();
    final settings = context.watch<AppSettingsProvider>();
    final user = auth.appUser;

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? AppColors.darkAccent : AppColors.primary;

    return Scaffold(
      appBar: PharmaGlassAppBar(
        centerTitle: false,
        title: Text(l10n.tabProfile),
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.md,
          AppSpacing.bottomNavClearance(context),
        ),
        children: [
          PharmaGlassSurface(
            useBlur: true,
            creamTint: true,
            borderRadius: AppSpacing.radiusCardLg,
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 32,
                  backgroundColor: accent.withValues(alpha: 0.16),
                  child: Icon(
                    user?.role == UserRole.pharmacist
                        ? Icons.medical_services_rounded
                        : Icons.person_rounded,
                    color: accent,
                    size: 32,
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        user?.name ?? '',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                      const SizedBox(height: AppSpacing.xxs),
                      Text(
                        user?.email ?? '',
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      GestureDetector(
                        onLongPress: kDebugMode && !kIsWeb
                            ? () => FirebaseCrashlytics.instance.crash()
                            : null,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: AppSpacing.sm,
                            vertical: AppSpacing.xxs + 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.accentBadge,
                            borderRadius:
                                BorderRadius.circular(AppSpacing.radiusPill),
                          ),
                          child: Text(
                            user?.isPharmacist == true
                                ? l10n.pharmacist
                                : l10n.patient,
                            style: Theme.of(context)
                                .textTheme
                                .bodySmall
                                ?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          const WebPwaCard(),
          const SizedBox(height: AppSpacing.md),
          const ReminderReliabilityCard(),
          const SizedBox(height: AppSpacing.md),
          const SyncStatusCard(),
          const SizedBox(height: AppSpacing.lg),
          Card(
            child: Column(
              children: [
                SwitchListTile(
                  secondary: const Icon(Icons.dark_mode_outlined),
                  title: Text(l10n.get('darkMode')),
                  value: settings.isDark,
                  onChanged: (_) => settings.toggleTheme(),
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.translate_rounded),
                  title: Text(l10n.get('language')),
                  subtitle: Text(
                    settings.isArabic ? l10n.arabic : l10n.english,
                  ),
                  trailing: Switch(
                    value: settings.isArabic,
                    onChanged: (isAr) =>
                        settings.setLanguageCode(isAr ? 'ar' : 'en'),
                  ),
                ),
                const Divider(),
                if (user?.isPatient == true) ...[
                  ListTile(
                    leading: const Icon(Icons.support_agent_rounded),
                    title: Text(l10n.get('myPharmacist')),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const MyPharmacistScreen(),
                        ),
                      );
                    },
                  ),
                  const Divider(),
                ],
                ListTile(
                  leading: const Icon(Icons.history_rounded),
                  title: Text(
                    l10n.isArabic ? 'المحفوظات والسجل' : 'Saved / History',
                  ),
                  subtitle: Text(
                    l10n.isArabic
                        ? 'محادثات الذكاء الاصطناعي، التفاعلات، الوصفات'
                        : 'AI chats, interactions, prescriptions',
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const SavedHistoryHubScreen(),
                      ),
                    );
                  },
                ),
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.notifications_outlined),
                  title: Text(l10n.get('notifications')),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const NotificationsScreen(),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          PharmaPrimaryButton(
            label: l10n.logout,
            backgroundColor: AppColors.danger,
            foregroundColor: Colors.white,
            icon: Icons.logout_rounded,
            onPressed: auth.signOut,
          ),
        ],
      ),
    );
  }
}
