import 'dart:async';

import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/ai_conversation_model.dart';
import '../../models/ai_message_model.dart';
import '../../services/firestore_service.dart';
import '../../services/functions_service.dart';
import '../../services/offline_outbox_service.dart';
import '../../services/remote_config_service.dart';
import '../../widgets/widgets.dart';
import '../auth/auth_provider.dart';
import '../history/saved_history_hub_screen.dart';

/// Multi-conversation AI Assistant backed by the Cloudflare Worker failover chain
/// (`Gemini -> Cloudflare Workers AI -> Groq`), owner-only Firestore conversations
/// (`users/{uid}/aiConversations/{id}/messages`), automatic legacy migration,
/// large readable result boxes (Copy / Share / Expand + provider badge),
/// and 4-option provider picker (`Auto`, `Gemini`, `Cloudflare Workers AI`, `Groq`).
class AiAssistantScreen extends StatefulWidget {
  const AiAssistantScreen({
    super.key,
    this.initialConversationId,
    this.initialPrompt,
    this.initialMedicineContext,
    this.embeddedInShell = false,
  });

  final String? initialConversationId;
  final String? initialPrompt;
  final MedicineAiContext? initialMedicineContext;
  final bool embeddedInShell;

  @override
  State<AiAssistantScreen> createState() => _AiAssistantScreenState();
}

class _AiAssistantScreenState extends State<AiAssistantScreen> {
  final _promptController = TextEditingController();
  final _scrollController = ScrollController();

  String? _activeConversationId;
  MedicineAiContext? _medicineContext;
  bool _medicineContextDismissed = false;
  bool _suggestedPromptSeeded = false;
  String? _migratedForUid;
  bool _initialPromptSent = false;
  bool _sending = false;
  int _requestSeq = 0;
  final List<AiChatMessage> _localMessages = <AiChatMessage>[];
  bool _cloudPersistWarned = false;
  DateTime? _lastSendAt;
  String? _lastFailedPrompt;
  String? _inlineError;
  int _lastCount = 0;
  String _preferredProvider = 'auto';
  bool _allowFallback = true;

  bool get _hasInitialPrompt =>
      (widget.initialPrompt?.trim().isNotEmpty ?? false) ||
      widget.initialMedicineContext != null;

  @override
  void initState() {
    super.initState();
    _activeConversationId = widget.initialConversationId;
    _medicineContext = widget.initialMedicineContext;
    final initPrompt = widget.initialPrompt?.trim() ?? '';
    if (initPrompt.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _initialPromptSent) return;
        _initialPromptSent = true;
        _sendPrompt(overrideText: initPrompt);
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_medicineContext != null &&
        !_suggestedPromptSeeded &&
        _promptController.text.isEmpty) {
      _suggestedPromptSeeded = true;
      final isAr = AppLocalizations.of(context).isArabic;
      final ctx = _medicineContext!;
      final meta = ctx.strength.isNotEmpty ? ' (${ctx.strength})' : '';
      _promptController.text = isAr
          ? 'اشرح لي دواء ${ctx.name}$meta: استخداماته، الآثار الجانبية الشائعة، وأهم التحذيرات.'
          : 'Tell me about ${ctx.name}$meta: uses, common side effects, and key warnings.';
    }
    final uid = context.read<AppAuthProvider>().appUser?.uid ?? '';
    if (uid.isNotEmpty && _migratedForUid != uid) {
      _migratedForUid = uid;
      final isAr = AppLocalizations.of(context).isArabic;
      final firestore = context.read<FirestoreService>();
      firestore
          .migrateLegacyAiMessagesIfNeeded(uid, isArabic: isAr)
          .then((migratedId) {
        if (!mounted) return;
        if (!_hasInitialPrompt &&
            _activeConversationId == null &&
            migratedId != null) {
          setState(() => _activeConversationId = migratedId);
        }
      }).catchError((_) {});
    }
  }

  @override
  void dispose() {
    _promptController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  static String _friendlyProviderLabel(String? provider) {
    switch (provider?.toLowerCase()) {
      case 'gemini':
        return 'Gemini';
      case 'cloudflare':
        return 'Workers AI';
      case 'groq':
        return 'Groq';
      default:
        return '';
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _startNewChat() async {
    final uid = context.read<AppAuthProvider>().appUser?.uid ?? '';
    if (uid.isEmpty || _sending) return;
    final l10n = AppLocalizations.of(context);
    final conv = await context.read<FirestoreService>().createAiConversation(
          uid,
          title: l10n.isArabic ? 'محادثة جديدة' : 'New Conversation',
        );
    if (!mounted) return;
    setState(() {
      _activeConversationId = conv.id;
      _medicineContext = null;
      _medicineContextDismissed = false;
      _localMessages.clear();
      _inlineError = null;
      _lastFailedPrompt = null;
      _lastCount = 0;
    });
  }

  Future<void> _renameConversation(AiConversation conv) async {
    final uid = context.read<AppAuthProvider>().appUser?.uid ?? '';
    if (uid.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    final ctrl = TextEditingController(text: conv.title);
    final saved = await AppDialog.show<String>(
      context,
      builder: (ctx) => AppDialog(
        type: AppAlertType.info,
        icon: Icons.edit_outlined,
        title: l10n.isArabic ? 'تعديل عنوان المحادثة' : 'Rename Chat',
        content: TextField(controller: ctrl, autofocus: true),
        primaryLabel: l10n.save,
        onPrimary: () => Navigator.pop(ctx, ctrl.text.trim()),
        secondaryLabel: l10n.cancel,
        onSecondary: () => Navigator.pop(ctx),
      ),
    );
    ctrl.dispose();
    if (saved != null && saved.isNotEmpty && mounted) {
      await context
          .read<FirestoreService>()
          .renameAiConversation(uid, conv.id, saved);
    }
  }

  Future<void> _showConversationsSheet() async {
    final uid = context.read<AppAuthProvider>().appUser?.uid ?? '';
    if (uid.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final firestore = context.read<FirestoreService>();
    final fmt = DateFormat.yMMMd(l10n.locale.languageCode).add_jm();
    String searchQuery = '';

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: isDark ? AppColors.darkSurface : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSpacing.radiusCard),
        ),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.72,
          minChildSize: 0.45,
          maxChildSize: 0.92,
          builder: (ctx, scrollCtrl) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpacing.lg,
                  AppSpacing.md,
                  AppSpacing.md,
                  AppSpacing.xs,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        l10n.isArabic ? 'المحادثات السابقة' : 'Conversations',
                        style: Theme.of(context).textTheme.headlineSmall,
                      ),
                    ),
                    FilledButton.icon(
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: Text(l10n.isArabic ? 'جديدة' : 'New chat'),
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await _startNewChat();
                      },
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.xs,
                ),
                child: TextField(
                  onChanged: (v) =>
                      setSheetState(() => searchQuery = v.trim().toLowerCase()),
                  decoration: InputDecoration(
                    hintText: l10n.isArabic
                        ? 'ابحث في المحادثات...'
                        : 'Search conversations...',
                    prefixIcon: const Icon(Icons.search_rounded),
                  ),
                ),
              ),
              Expanded(
                child: StreamBuilder<List<AiConversation>>(
                  stream: firestore.watchAiConversations(uid),
                  builder: (ctx, snap) {
                    if (snap.hasError) {
                      return PharmaErrorView(
                        message: localizedFirestoreError(snap.error, l10n),
                        onRetry: () {
                          firestore.invalidateStream('aiConvs:$uid');
                          setSheetState(() {});
                        },
                      );
                    }
                    final all = snap.data ?? const <AiConversation>[];
                    final list = all
                        .where(
                          (c) =>
                              searchQuery.isEmpty ||
                              c.title.toLowerCase().contains(searchQuery) ||
                              c.lastMessagePreview
                                  .toLowerCase()
                                  .contains(searchQuery),
                        )
                        .toList();
                    if (list.isEmpty) {
                      return PharmaEmptyView(
                        icon: Icons.chat_bubble_outline_rounded,
                        title: l10n.isArabic
                            ? 'لا توجد محادثات بعد'
                            : 'No conversations yet',
                        subtitle: l10n.isArabic
                            ? 'اضغط جديدة لبدء محادثة.'
                            : 'Tap New chat to start a conversation.',
                      );
                    }
                    return ListView.separated(
                      controller: scrollCtrl,
                      padding: const EdgeInsets.all(AppSpacing.md),
                      itemCount: list.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (ctx, index) {
                        final conv = list[index];
                        final active = conv.id == _activeConversationId;
                        return ListTile(
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                          tileColor: active
                              ? AppColors.primary.withValues(alpha: 0.1)
                              : null,
                          leading: Icon(
                            active
                                ? Icons.chat_rounded
                                : Icons.chat_bubble_outline_rounded,
                            color: active
                                ? AppColors.primary
                                : Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                          ),
                          title: Text(
                            conv.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            '${conv.messageCount} ${l10n.isArabic ? 'رسالة' : 'msgs'} • ${fmt.format(conv.updatedAt)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.edit_outlined, size: 19),
                                onPressed: () => _renameConversation(conv),
                              ),
                              IconButton(
                                icon: const Icon(
                                  Icons.delete_outline_rounded,
                                  color: AppColors.danger,
                                  size: 20,
                                ),
                                onPressed: () async {
                                  final ok = await AppDialog.confirm(
                                    ctx,
                                    isDestructive: true,
                                    icon: Icons.delete_outline_rounded,
                                    title: conv.title,
                                    message: l10n.get('confirmDelete'),
                                    confirmLabel: l10n.get('delete'),
                                    cancelLabel: l10n.cancel,
                                  );
                                  if (ok) {
                                    await firestore.deleteAiConversation(
                                      uid,
                                      conv.id,
                                    );
                                    if (_activeConversationId == conv.id &&
                                        mounted) {
                                      setState(
                                        () => _activeConversationId = null,
                                      );
                                    }
                                  }
                                },
                              ),
                            ],
                          ),
                          onTap: () {
                            setState(() {
                              _activeConversationId = conv.id;
                              _medicineContext = conv.medicineContext;
                              _medicineContextDismissed = false;
                              _localMessages.clear();
                              _inlineError = null;
                              _lastFailedPrompt = null;
                            });
                            Navigator.pop(ctx);
                          },
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _showProviderPicker() async {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final options = <(String, String)>[
      (
        'auto',
        l10n.isArabic ? 'تلقائي (سلسلة الاحتياطي)' : 'Auto (Failover Chain)',
      ),
      ('gemini', 'Gemini (gemini-3-flash-preview)'),
      ('cloudflare', 'Cloudflare Workers AI'),
      ('groq', 'Groq (openai/gpt-oss-120b)'),
    ];

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: isDark ? AppColors.darkSurface : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSpacing.radiusCard),
        ),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  l10n.isArabic ? 'مزوّد الذكاء الاصطناعي' : 'AI Provider',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: AppSpacing.xs),
                ...options.map((opt) {
                  final selected = _preferredProvider == opt.$1;
                  return ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(
                      selected
                          ? Icons.radio_button_checked_rounded
                          : Icons.radio_button_off_rounded,
                      color: selected
                          ? AppColors.primary
                          : Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    title: Text(opt.$2),
                    onTap: () {
                      setState(() => _preferredProvider = opt.$1);
                      setSheetState(() {});
                    },
                  );
                }),
                const Divider(),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(
                    l10n.isArabic
                        ? 'الانتقال تلقائيًا عند الفشل'
                        : 'Fallback automatically if unavailable',
                  ),
                  value: _allowFallback,
                  onChanged: (v) {
                    setState(() => _allowFallback = v);
                    setSheetState(() {});
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<({String convId, bool isNew})> _resolveConvTarget(
    FirestoreService firestore,
    String uid,
  ) async {
    final existing = _activeConversationId ?? '';
    if (existing.isNotEmpty) return (convId: existing, isNew: false);
    if (uid.isEmpty) return (convId: '', isNew: false);
    final generatedId = firestore.newAiConversationId(uid);
    if (mounted && _activeConversationId == null) {
      setState(() => _activeConversationId = generatedId);
    }
    return (convId: generatedId, isNew: true);
  }

  Future<void> _saveMessageBestEffort(
    FirestoreService firestore,
    String uid,
    String convId,
    AiChatMessage message,
    bool isAr,
    AppLocalizations l10n, {
    bool isNewConversation = false,
  }) async {
    if (uid.isEmpty || convId.isEmpty) return;
    try {
      final outbox = context.read<OfflineOutboxService>();
      await outbox.enqueue(
        id: 'aimsg_${message.id}',
        type: OutboxOpType.saveAiMessage,
        docId: message.id,
        payload: {
          'conversationId': convId,
          'isUser': message.isUser,
          'content': message.content,
          if (message.disclaimer != null) 'disclaimer': message.disclaimer,
          'timestampIso': message.timestamp.toIso8601String(),
          if (message.provider != null) 'provider': message.provider,
          if (message.model != null) 'model': message.model,
          'isArabic': isAr,
          'isNewConversation': isNewConversation,
          if (isNewConversation && _medicineContext != null)
            'medicineContext': _medicineContext!.toMap(),
        },
        uidOverride: uid,
      );
      unawaited(outbox.processQueue());
    } catch (e) {
      debugPrint('[AiAssistant] saveAiConversationMessage skipped: $e');
      if (mounted && !_cloudPersistWarned) {
        _cloudPersistWarned = true;
        showFirestoreErrorToast(context, e, l10n);
      }
    }
  }

  Future<void> _confirmDeleteMessagePair(
    List<AiChatMessage> messages,
    int index,
    String uid,
    String convId,
  ) async {
    if (uid.isEmpty || convId.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    final isAr = l10n.isArabic;
    final ok = await AppDialog.confirm(
      context,
      isDestructive: true,
      icon: Icons.delete_outline_rounded,
      title: isAr ? 'حذف الرسالة' : 'Delete message',
      message: isAr
          ? 'هل تريد حذف هذا السؤال وإجابته من المحادثة؟'
          : 'Delete this prompt and reply from the conversation?',
      confirmLabel: l10n.get('delete'),
      cancelLabel: l10n.cancel,
    );
    if (!ok || !mounted) return;
    final target = messages[index];
    final ids = <String>[target.id];
    if (!target.isUser && index > 0 && messages[index - 1].isUser) {
      ids.add(messages[index - 1].id);
    } else if (target.isUser &&
        index + 1 < messages.length &&
        !messages[index + 1].isUser) {
      ids.add(messages[index + 1].id);
    }
    setState(() {
      _localMessages.removeWhere((m) => ids.contains(m.id));
    });
    await context.read<FirestoreService>().deleteAiMessagePair(
          uid: uid,
          conversationId: convId,
          messageIds: ids,
        );
  }

  Future<void> _sendPrompt({
    String? overrideText,
    List<AiChatMessage> existingHistory = const [],
  }) async {
    final text = (overrideText ?? _promptController.text).trim();
    final now = DateTime.now();
    if (text.isEmpty || _sending) return;
    if (_lastSendAt != null &&
        now.difference(_lastSendAt!) < const Duration(milliseconds: 700)) {
      return;
    }
    _lastSendAt = now;

    final auth = context.read<AppAuthProvider>();
    final uid = auth.appUser?.uid ?? '';
    final role = auth.appUser?.role.name ?? 'patient';
    final l10n = AppLocalizations.of(context);
    final isAr = l10n.isArabic;
    final lang = l10n.locale.languageCode;
    final firestore = context.read<FirestoreService>();
    final functions = context.read<FunctionsService>();
    final reqSeq = ++_requestSeq;

    final userMsg = AiChatMessage(
      id: '${now.microsecondsSinceEpoch}_u',
      isUser: true,
      content: text,
      timestamp: now,
    );

    final convTarget = await _resolveConvTarget(firestore, uid);

    setState(() {
      _sending = true;
      _inlineError = null;
      _lastFailedPrompt = null;
      _localMessages.add(userMsg);
      _promptController.clear();
    });
    _scrollToBottom();

    // Persist user prompt + new conversation header in a single batch without blocking AI.
    if (convTarget.convId.isNotEmpty) {
      unawaited(
        _saveMessageBestEffort(
          firestore,
          uid,
          convTarget.convId,
          userMsg,
          isAr,
          l10n,
          isNewConversation: convTarget.isNew,
        ),
      );
    }

    try {
      final response = await functions.askAiAssistant(
        prompt: text,
        role: role,
        languageCode: lang,
        history: existingHistory.where((m) => !m.isError).toList(),
        preferredProvider: _preferredProvider,
        allowFallback: _allowFallback,
        medicineContext: _medicineContext,
      );
      if (!mounted || reqSeq != _requestSeq) return;

      final replyText = (response['reply'] as String?) ?? l10n.aiDisclaimer;
      final assistantMsg = AiChatMessage(
        id: '${DateTime.now().microsecondsSinceEpoch}_a',
        isUser: false,
        content: replyText,
        disclaimer: l10n.aiDisclaimer,
        timestamp: DateTime.now(),
        provider: response['provider'] as String?,
        model: response['model'] as String?,
      );

      setState(() {
        _localMessages.add(assistantMsg);
        _inlineError = null;
        _sending = false;
      });
      _scrollToBottom();

      if (convTarget.convId.isNotEmpty) {
        unawaited(
          _saveMessageBestEffort(
            firestore,
            uid,
            convTarget.convId,
            assistantMsg,
            isAr,
            l10n,
            isNewConversation: false,
          ),
        );
      }
    } catch (e) {
      if (!mounted || reqSeq != _requestSeq) return;
      final friendly = localizedAiError(e, l10n);
      setState(() {
        _lastFailedPrompt = text;
        _inlineError = friendly;
        _sending = false;
      });
      _scrollToBottom();
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final aiEnabled = context.watch<RemoteConfigService>().aiAssistantEnabled;
    final uid = context.watch<AppAuthProvider>().appUser?.uid ?? '';
    final firestore = context.read<FirestoreService>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final timeFmt = DateFormat.Hm(l10n.locale.languageCode);

    final suggestions = [
      l10n.get('aiSuggestion1'),
      l10n.get('aiSuggestion2'),
      l10n.get('aiSuggestion3'),
    ];

    return StreamBuilder<List<AiConversation>>(
      stream: firestore.watchAiConversations(uid),
      builder: (context, convSnap) {
        final convs = convSnap.data ?? const <AiConversation>[];
        final effectiveConvId = _activeConversationId ??
            (_hasInitialPrompt ? '' : (convs.isNotEmpty ? convs.first.id : ''));
        final activeConv = convs.cast<AiConversation?>().firstWhere(
              (c) => c?.id == effectiveConvId,
              orElse: () => null,
            );

        return StreamBuilder<List<AiChatMessage>>(
          stream: effectiveConvId.isNotEmpty
              ? firestore.watchAiConversationMessages(uid, effectiveConvId)
              : Stream.value(const <AiChatMessage>[]),
          builder: (context, snapshot) {
            final cloudMsgs = snapshot.data ?? const <AiChatMessage>[];
            final cloudIds = cloudMsgs.map((m) => m.id).toSet();
            final messages = <AiChatMessage>[
              ...cloudMsgs,
              ..._localMessages.where((m) => !cloudIds.contains(m.id)),
            ];
            if (messages.length != _lastCount) {
              _lastCount = messages.length;
              if (messages.isNotEmpty) _scrollToBottom();
            }

            final hasAnyContent =
                messages.isNotEmpty || _sending || _inlineError != null;
            final extraTailItems =
                (_sending ? 1 : 0) + (_inlineError != null ? 1 : 0);

            return Scaffold(
              resizeToAvoidBottomInset: false,
              appBar: PharmaGlassAppBar(
                centerTitle: false,
                title: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(l10n.tabAiAssistant),
                    if (activeConv != null)
                      Text(
                        activeConv.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
                actions: [
                  IconButton(
                    tooltip: l10n.isArabic ? 'محادثة جديدة' : 'New chat',
                    icon: const Icon(Icons.add_comment_outlined),
                    onPressed: _sending ? null : _startNewChat,
                  ),
                  IconButton(
                    tooltip:
                        l10n.isArabic ? 'المحادثات السابقة' : 'Conversations',
                    icon: const Icon(Icons.history_rounded),
                    onPressed: _showConversationsSheet,
                  ),
                  IconButton(
                    tooltip:
                        l10n.isArabic ? 'مزوّد الذكاء الاصطناعي' : 'AI Provider',
                    icon: const Icon(Icons.tune_rounded),
                    onPressed: _sending ? null : _showProviderPicker,
                  ),
                  IconButton(
                    tooltip:
                        l10n.isArabic ? 'المحفوظات والسجل' : 'Saved / History',
                    icon: const Icon(Icons.bookmarks_outlined),
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const SavedHistoryHubScreen(),
                        ),
                      );
                    },
                  ),
                ],
              ),
              body: SafeArea(
                top: false,
                bottom: false,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        AppSpacing.xs,
                        AppSpacing.md,
                        0,
                      ),
                      child: aiEnabled
                          ? PharmaSubtleAiNotice(message: l10n.aiDisclaimer)
                          : const MedicalSafetyBanner(
                              message:
                                  'AI Assistant is temporarily disabled by Remote Config.',
                              icon: Icons.info_outline_rounded,
                              isWarning: true,
                            ),
                    ),
                    if (snapshot.hasError)
                      Padding(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: PharmaErrorView(
                          message: localizedFirestoreError(snapshot.error, l10n),
                          onRetry: () {
                            firestore.invalidateStream(
                              'aiConvMsgs:$uid:$effectiveConvId',
                            );
                            setState(() {});
                          },
                        ),
                      )
                    else
                      Expanded(
                        child: !hasAnyContent
                            ? LayoutBuilder(
                                builder: (context, constraints) =>
                                    SingleChildScrollView(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: AppSpacing.md,
                                    vertical: AppSpacing.sm,
                                  ),
                                  child: ConstrainedBox(
                                    constraints: BoxConstraints(
                                      minHeight: (constraints.maxHeight -
                                              AppSpacing.md)
                                          .clamp(0.0, double.infinity),
                                    ),
                                    child: Center(
                                      child: PharmaGlassSurface(
                                        borderRadius: AppSpacing.radiusCard,
                                        padding:
                                            const EdgeInsets.all(AppSpacing.lg),
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            CircleAvatar(
                                              radius: 28,
                                              backgroundColor: AppColors.primary
                                                  .withValues(alpha: 0.12),
                                              child: Icon(
                                                Icons.auto_awesome_rounded,
                                                size: 28,
                                                color: isDark
                                                    ? AppColors.darkAccent
                                                    : AppColors.primary,
                                              ),
                                            ),
                                            const SizedBox(
                                              height: AppSpacing.sm,
                                            ),
                                            Text(
                                              l10n.tabAiAssistant,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .titleLarge,
                                              textAlign: TextAlign.center,
                                            ),
                                            const SizedBox(
                                              height: AppSpacing.sm,
                                            ),
                                            Wrap(
                                              spacing: AppSpacing.xs,
                                              runSpacing: AppSpacing.xs,
                                              alignment: WrapAlignment.center,
                                              children: suggestions
                                                  .map(
                                                    (s) => ActionChip(
                                                      label: Text(
                                                        s,
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                      onPressed: aiEnabled &&
                                                              !_sending
                                                          ? () =>
                                                              _promptController
                                                                  .text = s
                                                          : null,
                                                    ),
                                                  )
                                                  .toList(),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              )
                            : ListView.separated(
                                controller: _scrollController,
                                padding: const EdgeInsets.fromLTRB(
                                  AppSpacing.md,
                                  AppSpacing.sm,
                                  AppSpacing.md,
                                  AppSpacing.md,
                                ),
                                itemCount: messages.length + extraTailItems,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: AppSpacing.sm),
                                itemBuilder: (context, index) {
                                  if (index < messages.length) {
                                    final msg = messages[index];
                                    if (msg.isUser) {
                                      return GestureDetector(
                                        onLongPress: () =>
                                            _confirmDeleteMessagePair(
                                          messages,
                                          index,
                                          uid,
                                          effectiveConvId,
                                        ),
                                        child: _UserBubble(
                                          text: msg.content,
                                          timeLabel:
                                              timeFmt.format(msg.timestamp),
                                        ),
                                      );
                                    }
                                    final badge =
                                        _friendlyProviderLabel(msg.provider);
                                    final time = timeFmt.format(msg.timestamp);
                                    return GestureDetector(
                                      onLongPress: () =>
                                          _confirmDeleteMessagePair(
                                        messages,
                                        index,
                                        uid,
                                        effectiveConvId,
                                      ),
                                      child: PharmaResultBox(
                                        title: null,
                                        markdownBody: msg.content,
                                        providerBadge: badge.isNotEmpty
                                            ? '$badge • $time'
                                            : time,
                                        maxHeight: 420,
                                      ),
                                    );
                                  }
                                  final tailIdx = index - messages.length;
                                  if (_sending && tailIdx == 0) {
                                    return _TypingBubble(
                                      label: l10n.get('aiTyping'),
                                      cancelLabel: l10n.cancel,
                                      onCancel: () {
                                        _requestSeq++;
                                        if (mounted) {
                                          setState(() => _sending = false);
                                        }
                                      },
                                    );
                                  }
                                  return _InlineAiErrorBubble(
                                    message: _inlineError ??
                                        l10n.get('aiGenericError'),
                                    retryLabel: l10n.retry,
                                    onRetry: _lastFailedPrompt == null ||
                                            _sending
                                        ? null
                                        : () => _sendPrompt(
                                              overrideText: _lastFailedPrompt,
                                              existingHistory: messages,
                                            ),
                                  );
                                },
                              ),
                      ),
                    if (!_medicineContextDismissed &&
                        (_medicineContext ?? activeConv?.medicineContext) !=
                            null)
                      _MedicineContextCard(
                        ctx: _medicineContext ?? activeConv!.medicineContext!,
                        onRemove: () {
                          setState(() {
                            _medicineContext = null;
                            _medicineContextDismissed = true;
                          });
                        },
                      ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(
                        AppSpacing.md,
                        AppSpacing.xs,
                        AppSpacing.md,
                        widget.embeddedInShell
                            ? AppSpacing.chatComposerBottomPadding(
                                context,
                                extra: AppSpacing.xs,
                              )
                            : AppSpacing.sheetBottomPadding(
                                context,
                                extra: AppSpacing.xs,
                              ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _promptController,
                              textInputAction: TextInputAction.send,
                              enabled: aiEnabled && !_sending,
                              onSubmitted: (_) =>
                                  _sendPrompt(existingHistory: messages),
                              decoration: InputDecoration(
                                hintText: l10n.get('askAiHint'),
                                filled: true,
                                fillColor: isDark
                                    ? AppColors.darkSurfaceElevated
                                    : Colors.white.withValues(alpha: 0.9),
                                contentPadding: const EdgeInsets.symmetric(
                                  horizontal: AppSpacing.md,
                                  vertical: AppSpacing.sm + 2,
                                ),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(
                                    AppSpacing.radiusPill,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: AppSpacing.xs),
                          IconButton.filled(
                            onPressed: (!aiEnabled || _sending)
                                ? null
                                : () => _sendPrompt(existingHistory: messages),
                            icon: const Icon(Icons.send_rounded),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _MedicineContextCard extends StatelessWidget {
  const _MedicineContextCard({
    required this.ctx,
    required this.onRemove,
  });

  final MedicineAiContext ctx;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final isAr = AppLocalizations.of(context).isArabic;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? AppColors.darkAccent : AppColors.primary;
    final meta = [
      if (ctx.genericName.isNotEmpty) ctx.genericName,
      if (ctx.strength.isNotEmpty) '\u2066${ctx.strength}\u2069',
      if (ctx.dosageForm.isNotEmpty) '\u2066${ctx.dosageForm}\u2069',
      if (ctx.category.isNotEmpty)
        AppConstants.localizeCategory(ctx.category, isArabic: isAr),
    ].join(' • ');

    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpacing.md,
        AppSpacing.xxs,
        AppSpacing.md,
        AppSpacing.xxs,
      ),
      child: PharmaGlassSurface(
        borderRadius: AppSpacing.radiusMd,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Icon(Icons.medication_rounded, size: 18, color: accent),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          ctx.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style:
                              Theme.of(context).textTheme.labelLarge?.copyWith(
                                    color: accent,
                                    fontWeight: FontWeight.w700,
                                  ),
                        ),
                      ),
                      if (ctx.requiresPrescription || ctx.isPsychiatry) ...[
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1,
                          ),
                          decoration: BoxDecoration(
                            color: accent.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            'Rx',
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: accent,
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                  if (meta.isNotEmpty)
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                ],
              ),
            ),
            IconButton(
              tooltip: isAr ? 'إزالة' : 'Remove',
              onPressed: onRemove,
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
              icon: const Icon(Icons.close_rounded, size: 18),
            ),
          ],
        ),
      ),
    );
  }
}

class _UserBubble extends StatelessWidget {
  const _UserBubble({required this.text, required this.timeLabel});

  final String text;
  final String timeLabel;

  static final RegExp _arabicRe = RegExp(r'[\u0600-\u06FF]');

  @override
  Widget build(BuildContext context) {
    final isRtlText = _arabicRe.hasMatch(text);
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 332),
        child: Container(
          padding: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.sm + 4,
            AppSpacing.md,
            AppSpacing.xs + 4,
          ),
          decoration: BoxDecoration(
            color: AppColors.primary,
            borderRadius: BorderRadius.circular(AppSpacing.radiusCardMin),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Directionality(
                textDirection: isRtlText ? TextDirection.rtl : TextDirection.ltr,
                child: Text(
                  text,
                  style: Theme.of(context)
                      .textTheme
                      .bodyLarge
                      ?.copyWith(color: Colors.white),
                ),
              ),
              const SizedBox(height: 4),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Text(
                  timeLabel,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontSize: 10,
                        color: Colors.white.withValues(alpha: 0.78),
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TypingBubble extends StatefulWidget {
  const _TypingBubble({
    required this.label,
    required this.cancelLabel,
    this.onCancel,
  });

  final String label;
  final String cancelLabel;
  final VoidCallback? onCancel;

  @override
  State<_TypingBubble> createState() => _TypingBubbleState();
}

class _TypingBubbleState extends State<_TypingBubble> {
  Timer? _timer;
  int _elapsedSec = 0;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _elapsedSec += 1);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isAr = AppLocalizations.of(context).isArabic;
    final elapsedText = _elapsedSec > 0
        ? (isAr ? ' • $_elapsedSec ث' : ' • ${_elapsedSec}s')
        : '';
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: AppSpacing.xs + 2,
        ),
        decoration: BoxDecoration(
          color: isDark
              ? AppColors.darkSurfaceElevated
              : Colors.white.withValues(alpha: 0.88),
          borderRadius: BorderRadius.circular(AppSpacing.radiusCardMin),
          border: Border.all(
            color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: AppSpacing.xs),
            Text(
              '${widget.label}$elapsedText',
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (widget.onCancel != null) ...[
              const SizedBox(width: AppSpacing.xs),
              TextButton(
                style: TextButton.styleFrom(
                  minimumSize: const Size(48, 32),
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                onPressed: widget.onCancel,
                child: Text(widget.cancelLabel),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _InlineAiErrorBubble extends StatelessWidget {
  const _InlineAiErrorBubble({
    required this.message,
    required this.retryLabel,
    this.onRetry,
  });

  final String message;
  final String retryLabel;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        constraints: const BoxConstraints(maxWidth: 332),
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: isDark ? AppColors.darkDangerSoft : AppColors.dangerSoft,
          borderRadius: BorderRadius.circular(AppSpacing.radiusCardMin),
          border: Border.all(color: AppColors.danger.withValues(alpha: 0.55)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(
                  Icons.error_outline_rounded,
                  size: 18,
                  color: AppColors.danger,
                ),
                const SizedBox(width: AppSpacing.xs),
                Expanded(
                  child: Text(
                    message,
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                ),
              ],
            ),
            if (onRetry != null) ...[
              const SizedBox(height: AppSpacing.xs),
              TextButton.icon(
                onPressed: onRetry,
                icon: const Icon(Icons.refresh_rounded, size: 16),
                label: Text(retryLabel),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
