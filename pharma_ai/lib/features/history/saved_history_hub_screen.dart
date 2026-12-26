import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/ai_conversation_model.dart';
import '../../models/interaction_model.dart';
import '../../models/saved_ai_models.dart';
import '../../services/firestore_service.dart';
import '../../services/offline_outbox_service.dart';
import '../../widgets/widgets.dart';
import '../ai_assistant/ai_assistant_screen.dart';
import '../auth/auth_provider.dart';
import '../interactions/interaction_checker_screen.dart';
import '../ocr/prescription_ocr_screen.dart';

/// Unified owner-only Saved / History Hub reachable from Profile and AI Assistant.
/// Tabs: AI Conversations, Interaction Checks, and Prescriptions (metadata only).
class SavedHistoryHubScreen extends StatefulWidget {
  const SavedHistoryHubScreen({super.key, this.initialTab = 0});

  final int initialTab;

  @override
  State<SavedHistoryHubScreen> createState() => _SavedHistoryHubScreenState();
}

class _SavedHistoryHubScreenState extends State<SavedHistoryHubScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTab.clamp(0, 2),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<bool> _confirmDelete(String title) async {
    final l10n = AppLocalizations.of(context);
    return AppDialog.confirm(
      context,
      isDestructive: true,
      icon: Icons.delete_outline_rounded,
      title: title,
      message: l10n.get('confirmDelete'),
      confirmLabel: l10n.get('delete'),
      cancelLabel: l10n.cancel,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final uid = context.watch<AppAuthProvider>().appUser?.uid ?? '';
    final firestore = context.read<FirestoreService>();
    final fmt = DateFormat.yMMMd(l10n.locale.languageCode).add_jm();

    return Scaffold(
      appBar: PharmaGlassAppBar(
        centerTitle: false,
        title: Text(l10n.isArabic ? 'المحفوظات والسجل' : 'Saved / History'),
      ),
      body: SafeArea(
        top: false,
        child: StreamBuilder<List<AiConversation>>(
          stream: firestore.watchAiConversations(uid),
          builder: (context, convSnap) {
            return StreamBuilder<List<SavedInteraction>>(
              stream: firestore.watchSavedInteractions(uid),
              builder: (context, intSnap) {
                return StreamBuilder<List<SavedPrescription>>(
                  stream: firestore.watchSavedPrescriptions(uid),
                  builder: (context, rxSnap) {
                    final convs = convSnap.data ?? const <AiConversation>[];
                    final ints = intSnap.data ?? const <SavedInteraction>[];
                    final rxs = rxSnap.data ?? const <SavedPrescription>[];

                    return Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSpacing.md,
                            AppSpacing.sm,
                            AppSpacing.md,
                            AppSpacing.xs,
                          ),
                          child: TextField(
                            controller: _searchController,
                            onChanged: (v) =>
                                setState(() => _query = v.trim().toLowerCase()),
                            decoration: InputDecoration(
                              hintText: l10n.isArabic
                                  ? 'ابحث في المحفوظات...'
                                  : 'Search saved items...',
                              prefixIcon: const Icon(Icons.search_rounded),
                              suffixIcon: _query.isNotEmpty
                                  ? IconButton(
                                      icon: const Icon(Icons.close_rounded),
                                      onPressed: () {
                                        _searchController.clear();
                                        setState(() => _query = '');
                                      },
                                    )
                                  : null,
                            ),
                          ),
                        ),
                        TabBar(
                          controller: _tabController,
                          tabs: [
                            Tab(
                              text: l10n.isArabic
                                  ? 'المحادثات (${convs.length})'
                                  : 'Chats (${convs.length})',
                            ),
                            Tab(
                              text: l10n.isArabic
                                  ? 'التفاعلات (${ints.length})'
                                  : 'Interactions (${ints.length})',
                            ),
                            Tab(
                              text: l10n.isArabic
                                  ? 'الوصفات (${rxs.length})'
                                  : 'Rx (${rxs.length})',
                            ),
                          ],
                        ),
                        Expanded(
                          child: TabBarView(
                            controller: _tabController,
                            children: [
                              _buildConversationsTab(
                                uid: uid,
                                firestore: firestore,
                                snap: convSnap,
                                items: convs,
                                fmt: fmt,
                                l10n: l10n,
                              ),
                              _buildInteractionsTab(
                                uid: uid,
                                firestore: firestore,
                                snap: intSnap,
                                items: ints,
                                fmt: fmt,
                                l10n: l10n,
                              ),
                              _buildPrescriptionsTab(
                                uid: uid,
                                firestore: firestore,
                                snap: rxSnap,
                                items: rxs,
                                fmt: fmt,
                                l10n: l10n,
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildConversationsTab({
    required String uid,
    required FirestoreService firestore,
    required AsyncSnapshot<List<AiConversation>> snap,
    required List<AiConversation> items,
    required DateFormat fmt,
    required AppLocalizations l10n,
  }) {
    if (snap.connectionState == ConnectionState.waiting &&
        !snap.hasData &&
        !snap.hasError) {
      return PharmaLoadingTimeout(
        onRetry: () {
          firestore.invalidateStream('aiConvs:$uid');
          setState(() {});
        },
      );
    }
    if (snap.hasError) {
      return PharmaErrorView(
        message: localizedFirestoreError(snap.error, l10n),
        onRetry: () {
          firestore.invalidateStream('aiConvs:$uid');
          setState(() {});
        },
      );
    }
    final filtered = items
        .where(
          (c) =>
              _query.isEmpty ||
              c.title.toLowerCase().contains(_query) ||
              c.lastMessagePreview.toLowerCase().contains(_query),
        )
        .toList();
    if (filtered.isEmpty) {
      return PharmaEmptyView(
        icon: Icons.chat_bubble_outline_rounded,
        title: l10n.isArabic
            ? 'لا توجد محادثات محفوظة'
            : 'No saved AI conversations',
        subtitle: l10n.isArabic
            ? 'ابدأ محادثة مع المساعد الذكي ليتم حفظها هنا تلقائيًا.'
            : 'Start a chat with Pharma AI and it will appear here automatically.',
      );
    }
    return RefreshIndicator(
      onRefresh: () async {
        firestore.invalidateStream('aiConvs:$uid');
        setState(() {});
      },
      child: ListView.separated(
        padding: const EdgeInsets.all(AppSpacing.md),
        itemCount: filtered.length,
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
        itemBuilder: (context, index) {
          final c = filtered[index];
          return PharmaGlassSurface(
            borderRadius: AppSpacing.radiusCardMin,
            padding: const EdgeInsets.all(AppSpacing.md),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AiAssistantScreen(initialConversationId: c.id),
                ),
              );
            },
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: AppColors.primary.withValues(alpha: 0.12),
                  child: const Icon(
                    Icons.auto_awesome_rounded,
                    color: AppColors.primary,
                    size: 20,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        c.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (c.lastMessagePreview.isNotEmpty)
                        Text(
                          c.lastMessagePreview,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      Text(
                        '${c.messageCount} ${l10n.isArabic ? 'رسالة' : 'msgs'} • ${fmt.format(c.updatedAt)}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: l10n.get('delete'),
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: AppColors.danger,
                  ),
                  onPressed: () async {
                    if (await _confirmDelete(c.title)) {
                      await firestore.deleteAiConversation(uid, c.id);
                    }
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildInteractionsTab({
    required String uid,
    required FirestoreService firestore,
    required AsyncSnapshot<List<SavedInteraction>> snap,
    required List<SavedInteraction> items,
    required DateFormat fmt,
    required AppLocalizations l10n,
  }) {
    if (snap.connectionState == ConnectionState.waiting &&
        !snap.hasData &&
        !snap.hasError) {
      return PharmaLoadingTimeout(
        onRetry: () {
          firestore.invalidateStream('savedInteractions:$uid');
          setState(() {});
        },
      );
    }
    if (snap.hasError) {
      return PharmaErrorView(
        message: localizedFirestoreError(snap.error, l10n),
        onRetry: () {
          firestore.invalidateStream('savedInteractions:$uid');
          setState(() {});
        },
      );
    }
    final filtered = items
        .where(
          (i) =>
              _query.isEmpty ||
              i.title.toLowerCase().contains(_query) ||
              i.description.toLowerCase().contains(_query) ||
              i.severity.name.toLowerCase().contains(_query),
        )
        .toList();
    if (filtered.isEmpty) {
      return PharmaEmptyView(
        icon: Icons.compare_arrows_rounded,
        title: l10n.isArabic
            ? 'لا توجد فحوصات تفاعل محفوظة'
            : 'No saved interaction checks',
        subtitle: l10n.isArabic
            ? 'احفظ نتائج فحص التفاعلات الدوائية للرجوع إليها لاحقًا.'
            : 'Save drug interaction results to reopen them anytime.',
      );
    }
    return RefreshIndicator(
      onRefresh: () async {
        firestore.invalidateStream('savedInteractions:$uid');
        setState(() {});
      },
      child: ListView.separated(
        padding: const EdgeInsets.all(AppSpacing.md),
        itemCount: filtered.length,
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
        itemBuilder: (context, index) {
          final item = filtered[index];
          final sevColor = switch (item.severity) {
            InteractionSeverity.severe => AppColors.danger,
            InteractionSeverity.moderate => AppColors.warning,
            InteractionSeverity.mild => AppColors.success,
          };
          return PharmaGlassSurface(
            borderRadius: AppSpacing.radiusCardMin,
            padding: const EdgeInsets.all(AppSpacing.md),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => InteractionCheckerScreen(
                    initialResult: item.toResult(),
                    initialSavedId: item.id,
                  ),
                ),
              );
            },
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: sevColor.withValues(alpha: 0.14),
                  child: Icon(Icons.warning_amber_rounded, color: sevColor),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        '${item.severity.name.toUpperCase()} • ${fmt.format(item.createdAt)}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              color: sevColor,
                              fontWeight: FontWeight.w600,
                            ),
                      ),
                      if (item.description.isNotEmpty)
                        Text(
                          item.description,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: l10n.get('delete'),
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: AppColors.danger,
                  ),
                  onPressed: () async {
                    if (await _confirmDelete(item.title)) {
                      await firestore.deleteSavedInteraction(uid, item.id);
                    }
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Widget _buildPrescriptionsTab({
    required String uid,
    required FirestoreService firestore,
    required AsyncSnapshot<List<SavedPrescription>> snap,
    required List<SavedPrescription> items,
    required DateFormat fmt,
    required AppLocalizations l10n,
  }) {
    if (snap.connectionState == ConnectionState.waiting &&
        !snap.hasData &&
        !snap.hasError) {
      return PharmaLoadingTimeout(
        onRetry: () {
          firestore.invalidateStream('savedPrescriptions:$uid');
          setState(() {});
        },
      );
    }
    if (snap.hasError) {
      return PharmaErrorView(
        message: localizedFirestoreError(snap.error, l10n),
        onRetry: () {
          firestore.invalidateStream('savedPrescriptions:$uid');
          setState(() {});
        },
      );
    }
    final filtered = items
        .where(
          (r) =>
              _query.isEmpty ||
              r.title.toLowerCase().contains(_query) ||
              r.rawText.toLowerCase().contains(_query) ||
              r.items.any((m) => m.toLowerCase().contains(_query)),
        )
        .toList();
    if (filtered.isEmpty) {
      return PharmaEmptyView(
        icon: Icons.receipt_long_outlined,
        title: l10n.isArabic
            ? 'لا توجد وصفات محفوظة'
            : 'No saved prescriptions',
        subtitle: l10n.isArabic
            ? 'يتم حفظ البيانات المستخرجة فقط بينما تبقى الصور على الجهاز.'
            : 'Only extracted text metadata is saved; images stay local on device.',
      );
    }
    return RefreshIndicator(
      onRefresh: () async {
        firestore.invalidateStream('savedPrescriptions:$uid');
        setState(() {});
      },
      child: ListView.separated(
        padding: const EdgeInsets.all(AppSpacing.md),
        itemCount: filtered.length,
        separatorBuilder: (_, _) => const SizedBox(height: AppSpacing.sm),
        itemBuilder: (context, index) {
          final rx = filtered[index];
          final outbox = context.watch<OfflineOutboxService>();
          final isDark = Theme.of(context).brightness == Brightness.dark;
          final accent = isDark ? AppColors.darkAccent : AppColors.primary;
          final statusColor =
              rx.verifiedByPharmacist ? AppColors.success : accent;
          return PharmaGlassSurface(
            borderRadius: AppSpacing.radiusCardMin,
            padding: const EdgeInsets.all(AppSpacing.md),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PrescriptionOcrScreen(initialSaved: rx),
                ),
              );
            },
            child: Row(
              children: [
                CircleAvatar(
                  backgroundColor: statusColor.withValues(alpha: 0.14),
                  child: Icon(
                    rx.verifiedByPharmacist
                        ? Icons.verified_rounded
                        : Icons.document_scanner_outlined,
                    color: statusColor,
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        rx.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      Text(
                        '${rx.verifiedByPharmacist ? (l10n.isArabic ? 'معتمد' : 'Verified') : (l10n.isArabic ? 'قراءة بالذكاء الاصطناعي' : 'AI Reading')} • ${fmt.format(rx.createdAt)}',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                              fontWeight: FontWeight.w600,
                              color: statusColor,
                            ),
                      ),
                      if (outbox.pendingDocIds.contains(rx.id) ||
                          outbox.failedByDocId.containsKey(rx.id)) ...[
                        const SizedBox(height: 4),
                        PendingSyncBadge(
                          isPending: outbox.pendingDocIds.contains(rx.id),
                          isFailed: outbox.failedByDocId.containsKey(rx.id),
                        ),
                      ],
                      if (rx.items.length > 1)
                        Text(
                          rx.items.join(', '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: l10n.get('delete'),
                  icon: const Icon(
                    Icons.delete_outline_rounded,
                    color: AppColors.danger,
                  ),
                  onPressed: () async {
                    if (await _confirmDelete(rx.title)) {
                      await firestore.deleteSavedPrescription(uid, rx.id);
                    }
                  },
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
