import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/notification_model.dart';
import '../../services/firestore_service.dart';
import '../../services/offline_outbox_service.dart';
import '../../widgets/widgets.dart';
import '../ai_assistant/ai_assistant_screen.dart';
import '../auth/auth_provider.dart';
import '../medicines/medicines_screen.dart';
import '../profile/profile_screen.dart';
import 'patients_screen.dart';
import 'pharmacist_home_screen.dart';

/// Pharmacist role shell: Dashboard, Patients, AI (central raised), Medicines, Profile
/// with the floating pill bottom navigation bar.
class PharmacistShell extends StatefulWidget {
  const PharmacistShell({super.key});

  @override
  State<PharmacistShell> createState() => _PharmacistShellState();
}

class _PharmacistShellState extends State<PharmacistShell>
    with WidgetsBindingObserver {
  int _index = 0;
  late final List<Widget> _pages;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _pages = [
      PharmacistHomeScreen(
        onNavigateTab: (tab) => setState(() => _index = tab),
      ),
      const PatientsScreen(),
      const AiAssistantScreen(embeddedInShell: true),
      const MedicinesScreen(),
      const ProfileScreen(),
    ];
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      context.read<OfflineOutboxService>().processQueue();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final uid = context.watch<AppAuthProvider>().appUser?.uid ?? '';
    final firestore = context.read<FirestoreService>();

    return Scaffold(
      extendBody: true,
      resizeToAvoidBottomInset: false,
      body: IndexedStack(
        index: _index,
        children: _pages,
      ),
      bottomNavigationBar: StreamBuilder<List<AppNotification>>(
        stream: firestore.watchNotifications(uid),
        builder: (context, snapshot) {
          final unread = (snapshot.data ?? const <AppNotification>[])
              .where((n) => !n.isRead)
              .length;
          final navItems = [
            PharmaNavItem(
              icon: Icons.dashboard_outlined,
              activeIcon: Icons.dashboard_rounded,
              label: l10n.get('dashboard'),
              badgeCount: unread,
            ),
            PharmaNavItem(
              icon: Icons.people_outline_rounded,
              activeIcon: Icons.people_rounded,
              label: l10n.tabPatients,
            ),
            PharmaNavItem(
              icon: Icons.auto_awesome_outlined,
              activeIcon: Icons.auto_awesome_rounded,
              label: l10n.isArabic ? 'الذكي' : 'AI',
            ),
            PharmaNavItem(
              icon: Icons.medication_outlined,
              activeIcon: Icons.medication_rounded,
              label: l10n.tabMedicines,
            ),
            PharmaNavItem(
              icon: Icons.person_outline_rounded,
              activeIcon: Icons.person_rounded,
              label: l10n.tabProfile,
            ),
          ];
          return PharmaFloatingNavBar(
            items: navItems,
            currentIndex: _index,
            onTap: (value) => setState(() => _index = value),
          );
        },
      ),
    );
  }
}
