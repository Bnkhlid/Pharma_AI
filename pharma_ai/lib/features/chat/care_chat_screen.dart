import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/care_chat_model.dart';
import '../../services/firestore_service.dart';
import '../../services/offline_outbox_service.dart';
import '../../widgets/widgets.dart';
import '../auth/auth_provider.dart';

/// Shared linked-pair chat screen enforced by Firestore `careThreads` rules.
/// Supports chronological order, timestamps, unread resets, EN/AR RTL, and
/// keyboard-safe pinned input.
class CareChatScreen extends StatefulWidget {
  const CareChatScreen({
    super.key,
    required this.pharmacistId,
    required this.patientId,
    required this.pharmacistName,
    required this.patientName,
    this.pharmacyName = '',
    this.initialDraft,
  });

  final String pharmacistId;
  final String patientId;
  final String pharmacistName;
  final String patientName;
  final String pharmacyName;
  final String? initialDraft;

  @override
  State<CareChatScreen> createState() => _CareChatScreenState();
}

class _CareChatScreenState extends State<CareChatScreen> {
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  int _lastCount = 0;
  int _retryEpoch = 0;
  Stream<CareThread?>? _threadStream;
  Stream<List<CareMessage>>? _messagesStream;
  FirestoreService? _firestore;

  String get _threadId =>
      CareThread.threadIdFor(widget.pharmacistId, widget.patientId);

  @override
  void initState() {
    super.initState();
    final draft = widget.initialDraft?.trim() ?? '';
    if (draft.isNotEmpty) {
      _controller.text = draft;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _markRead());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final fs = context.read<FirestoreService>();
    if (_firestore != fs || _threadStream == null || _messagesStream == null) {
      _firestore = fs;
      _initStreams(fs);
    }
  }

  void _initStreams(FirestoreService fs) {
    _threadStream = fs.watchCareThread(_threadId);
    _messagesStream = fs.watchCareMessages(_threadId);
  }

  void _retryChat() {
    final fs = _firestore ?? context.read<FirestoreService>();
    fs.invalidateCareChat(_threadId);
    setState(() {
      _retryEpoch++;
      _initStreams(fs);
    });
    _markRead();
  }

  @override
  void dispose() {
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _markRead({DateTime? latestPeerMessageAt}) async {
    final user = context.read<AppAuthProvider>().appUser;
    if (user == null) return;
    try {
      await context.read<FirestoreService>().markCareThreadRead(
            threadId: _threadId,
            isPharmacist: user.isPharmacist,
            latestPeerMessageAt: latestPeerMessageAt,
          );
    } catch (_) {
      // Ignore if thread does not exist yet or offline.
    }
  }

  Future<void> _confirmClearChat() async {
    final l10n = AppLocalizations.of(context);
    final ok = await AppDialog.confirm(
      context,
      isDestructive: true,
      icon: Icons.delete_sweep_outlined,
      title: l10n.get('clearChat'),
      message: l10n.get('clearChatConfirm'),
      confirmLabel: l10n.get('clearChat'),
      cancelLabel: l10n.cancel,
    );
    if (!ok || !mounted) return;
    await context.read<FirestoreService>().clearCareThreadForMe(_threadId);
  }

  Future<void> _showMessageActions(
    CareMessage msg, {
    required bool isMe,
    required bool isFailed,
    OutboxItem? failedItem,
  }) async {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final firestore = context.read<FirestoreService>();
    final outbox = context.read<OfflineOutboxService>();
    final myUid = context.read<AppAuthProvider>().appUser?.uid ?? '';

    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: isDark ? AppColors.darkSurface : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSpacing.radiusCard),
        ),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (isFailed && failedItem != null) ...[
                ListTile(
                  leading: const Icon(Icons.refresh_rounded, color: AppColors.primary),
                  title: Text(l10n.retry),
                  onTap: () {
                    Navigator.pop(ctx);
                    outbox.retryItem(failedItem.id);
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.delete_outline_rounded, color: AppColors.danger),
                  title: Text(l10n.get('delete')),
                  onTap: () {
                    Navigator.pop(ctx);
                    outbox.discardFailedByDocId(msg.id);
                  },
                ),
              ],
              ListTile(
                leading: const Icon(Icons.visibility_off_outlined),
                title: Text(l10n.get('deleteForMe')),
                onTap: () async {
                  Navigator.pop(ctx);
                  await firestore.hideCareMessageForMe(msg.id);
                  if (!mounted) return;
                  AppSnackBar.show(
                    context,
                    type: AppAlertType.info,
                    message: l10n.isArabic ? 'تم الحذف لديّ' : 'Deleted for you',
                    actionLabel: l10n.get('undo'),
                    onAction: () => firestore.unhideCareMessageForMe(msg.id),
                  );
                },
              ),
              if (isMe && !msg.deletedForEveryone && !isFailed)
                ListTile(
                  leading: const Icon(
                    Icons.delete_forever_outlined,
                    color: AppColors.danger,
                  ),
                  title: Text(
                    l10n.get('deleteForEveryone'),
                    style: const TextStyle(
                      color: AppColors.danger,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await firestore.deleteCareMessageForEveryone(
                      uid: myUid,
                      threadId: _threadId,
                      messageId: msg.id,
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;
      _scrollController.animateTo(
        _scrollController.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    });
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    final sender = context.read<AppAuthProvider>().appUser;
    if (sender == null) return;
    final l10n = AppLocalizations.of(context);
    final firestore = context.read<FirestoreService>();

    // Instant non-blocking clear so the user can keep typing immediately.
    _controller.clear();
    _scrollToBottom();

    final clientMsgId =
        'cmsg_${sender.uid}_${DateTime.now().microsecondsSinceEpoch}';
    try {
      await firestore
          .sendCareMessage(
            pharmacistId: widget.pharmacistId,
            patientId: widget.patientId,
            pharmacistName: widget.pharmacistName,
            patientName: widget.patientName,
            pharmacyName: widget.pharmacyName,
            sender: sender,
            text: text,
            messageId: clientMsgId,
          )
          .timeout(const Duration(seconds: 10));
    } catch (e) {
      debugPrint('[CareChat] sendCareMessage error: $e');
      if (!mounted) return;
      final raw = e.toString().toLowerCase();
      // Only restore input if the write was permanently rejected (e.g. permission-denied);
      // for quota/timeout, Firestore keeps the single clientMsgId batch safely queued locally.
      if (raw.contains('permission-denied') && _controller.text.isEmpty) {
        _controller.text = text;
      }
      showFirestoreErrorToast(context, e, l10n);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final currentUser = context.watch<AppAuthProvider>().appUser;
    final myUid = currentUser?.uid ?? '';
    final isPharmacist = currentUser?.isPharmacist ?? false;
    final peerTitle =
        isPharmacist ? widget.patientName : widget.pharmacistName;
    final peerSubtitle =
        isPharmacist ? l10n.patient : widget.pharmacyName;
    final firestore = context.read<FirestoreService>();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final timeFmt = DateFormat.Hm(l10n.locale.languageCode);

    return Scaffold(
      resizeToAvoidBottomInset: false,
      appBar: PharmaGlassAppBar(
        centerTitle: false,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              peerTitle.isNotEmpty ? peerTitle : l10n.get('careChat'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (peerSubtitle.isNotEmpty)
              Text(
                peerSubtitle,
                style: Theme.of(context).textTheme.bodySmall,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: l10n.get('clearChat'),
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: _confirmClearChat,
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: StreamBuilder<CareThread?>(
                stream: _threadStream,
                builder: (context, threadSnap) {
                  final thread = threadSnap.data;
                  return StreamBuilder<List<CareMessage>>(
                    stream: _messagesStream,
                    builder: (context, snapshot) {
                      final cachedFallback =
                          firestore.peekCachedCareMessages(_threadId);
                      final messages = snapshot.data ?? cachedFallback;
                      if (snapshot.connectionState == ConnectionState.waiting &&
                          !snapshot.hasData &&
                          !snapshot.hasError &&
                          messages.isEmpty) {
                        return PharmaLoadingTimeout(
                          key: ValueKey('care_chat_timeout_$_retryEpoch'),
                          onRetry: _retryChat,
                        );
                      }
                      if (snapshot.hasError && messages.isEmpty) {
                        return PharmaErrorView(
                          message:
                              localizedFirestoreError(snapshot.error, l10n),
                          onRetry: _retryChat,
                        );
                      }
                      if (messages.length != _lastCount) {
                        _lastCount = messages.length;
                        if (messages.isNotEmpty) {
                          _scrollToBottom();
                          final peerMsgs =
                              messages.where((m) => m.senderId != myUid);
                          final latestPeer = peerMsgs.isNotEmpty
                              ? peerMsgs.last.createdAt
                              : null;
                          WidgetsBinding.instance.addPostFrameCallback(
                            (_) => _markRead(latestPeerMessageAt: latestPeer),
                          );
                        }
                      }

                      if (messages.isEmpty) {
                        return PharmaEmptyView(
                          icon: Icons.chat_bubble_outline_rounded,
                          title: l10n.get('careChat'),
                          subtitle: l10n.get('noMessagesYet'),
                        );
                      }

                      return Column(
                        children: [
                          if (snapshot.hasError)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(
                                AppSpacing.md,
                                AppSpacing.xs,
                                AppSpacing.md,
                                0,
                              ),
                              child: AppBanner(
                                type: AppAlertType.warning,
                                message: localizedFirestoreError(
                                  snapshot.error,
                                  l10n,
                                ),
                                trailing: TextButton(
                                  onPressed: _retryChat,
                                  child: Text(l10n.retry),
                                ),
                              ),
                            ),
                          Expanded(
                            child: Consumer<OfflineOutboxService>(
                              builder: (context, outbox, _) =>
                                  ListView.separated(
                                controller: _scrollController,
                                padding: const EdgeInsets.all(AppSpacing.md),
                                itemCount: messages.length,
                                separatorBuilder: (_, _) =>
                                    const SizedBox(height: AppSpacing.sm),
                                itemBuilder: (context, index) {
                                  final msg = messages[index];
                                  final isMe = msg.senderId == myUid;
                                  final isPending =
                                      outbox.pendingDocIds.contains(msg.id);
                                  final failedItem =
                                      outbox.failedByDocId[msg.id];
                                  final isFailed = failedItem != null;
                                  final tick = msg.tickState(
                                    isPendingInOutbox: isPending,
                                    isFailedInOutbox: isFailed,
                                    thread: thread,
                                    isSenderPharmacist: isPharmacist,
                                  );
                          return Align(
                            alignment: isMe
                                ? AlignmentDirectional.centerEnd
                                : AlignmentDirectional.centerStart,
                            child: GestureDetector(
                              onLongPress: () => _showMessageActions(
                                msg,
                                isMe: isMe,
                                isFailed: isFailed,
                                failedItem: failedItem,
                              ),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 310),
                                child: Container(
                                  padding: const EdgeInsets.fromLTRB(
                                    AppSpacing.md,
                                    AppSpacing.sm + 2,
                                    AppSpacing.md,
                                    AppSpacing.xs + 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: isMe
                                        ? AppColors.primary
                                        : (isDark
                                            ? AppColors.darkSurfaceElevated
                                            : Colors.white
                                                .withValues(alpha: 0.9)),
                                    borderRadius: BorderRadius.circular(
                                      AppSpacing.radiusCardMin,
                                    ),
                                    border: isMe
                                        ? null
                                        : Border.all(
                                            color: isDark
                                                ? AppColors.darkBorder
                                                : AppColors.lightBorder,
                                          ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (msg.deletedForEveryone)
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.block_rounded,
                                              size: 15,
                                              color: isMe
                                                  ? Colors.white.withValues(
                                                      alpha: 0.72,
                                                    )
                                                  : Theme.of(context)
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                            ),
                                            const SizedBox(width: 6),
                                            Flexible(
                                              child: Text(
                                                l10n.get(
                                                  'messageDeletedPlaceholder',
                                                ),
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodyMedium
                                                    ?.copyWith(
                                                      fontStyle:
                                                          FontStyle.italic,
                                                      color: isMe
                                                          ? Colors.white
                                                              .withValues(
                                                              alpha: 0.80,
                                                            )
                                                          : Theme.of(context)
                                                              .colorScheme
                                                              .onSurfaceVariant,
                                                    ),
                                              ),
                                            ),
                                          ],
                                        )
                                      else
                                        Text(
                                          msg.text,
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodyLarge
                                              ?.copyWith(
                                                color:
                                                    isMe ? Colors.white : null,
                                              ),
                                        ),
                                      const SizedBox(height: 3),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        mainAxisAlignment:
                                            MainAxisAlignment.end,
                                        children: [
                                          Text(
                                            timeFmt.format(msg.createdAt),
                                            style: Theme.of(context)
                                                .textTheme
                                                .labelSmall
                                                ?.copyWith(
                                                  fontSize: 10,
                                                  color: isMe
                                                      ? Colors.white.withValues(
                                                          alpha: 0.78,
                                                        )
                                                      : Theme.of(context)
                                                          .colorScheme
                                                          .onSurfaceVariant,
                                                ),
                                          ),
                                          if (isMe) ...[
                                            const SizedBox(width: 4),
                                            _MessageTickIcon(
                                              state: tick,
                                              isArabic: l10n.isArabic,
                                            ),
                                          ],
                                        ],
                                      ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                        ),
                      ),
                    ],
                  );
                },
              );
            },
          ),
        ),
            _RoleQuickRepliesBar(
              isPharmacist: isPharmacist,
              isArabic: l10n.isArabic,
              onPick: (text) {
                _controller.text = text;
                _controller.selection = TextSelection.fromPosition(
                  TextPosition(offset: text.length),
                );
              },
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.xs,
                AppSpacing.md,
                AppSpacing.sheetBottomPadding(context, extra: AppSpacing.xs),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: l10n.get('chatPlaceholder'),
                        filled: true,
                        fillColor: isDark
                            ? AppColors.darkSurfaceElevated
                            : Colors.white.withValues(alpha: 0.9),
                        border: OutlineInputBorder(
                          borderRadius:
                              BorderRadius.circular(AppSpacing.radiusPill),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  IconButton.filled(
                    onPressed: _send,
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Role-specific one-tap quick templates tailored for Pharmacist vs Patient.
class _RoleQuickRepliesBar extends StatelessWidget {
  const _RoleQuickRepliesBar({
    required this.isPharmacist,
    required this.isArabic,
    required this.onPick,
  });

  final bool isPharmacist;
  final bool isArabic;
  final ValueChanged<String> onPick;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? AppColors.darkAccent : AppColors.primary;
    final items = isPharmacist
        ? (isArabic
            ? const [
                ('تذكير بالجرعة', 'من فضلك تأكد من تناول جرعتك في موعدها اليوم.'),
                ('الأعراض الجانبية', 'هل لاحظت أي أعراض جانبية بعد الجرعة الأخيرة؟'),
                ('متابعة الحالة', 'كيف تشعر اليوم؟ هل هناك تحسن ملحوظ؟'),
                ('تفاصيل الدواء', 'من فضلك أرسل لي اسم الدواء والتركيز الموجود معك.'),
              ]
            : const [
                ('Dose reminder', 'Please remember to take your scheduled dose today.'),
                ('Side effects', 'Have you noticed any side effects after your last dose?'),
                ('Follow-up', 'How are you feeling today? Any noticeable improvement?'),
                ('Med details', 'Please share the exact medicine name and strength you have.'),
              ])
        : (isArabic
            ? const [
                ('عرض جانبي', 'ظهرت عندي أعراض جانبية بعد أخذ الدواء: '),
                ('إعادة صرف', 'أحتاج إعادة صرف دواء: '),
                ('نسيت جرعة', 'نسيت تناول جرعة دواء: '),
                ('سؤال عن الجرعة', 'عندي سؤال بخصوص جرعة دواء: '),
              ]
            : const [
                ('Side effect', 'I noticed a side effect after taking: '),
                ('Refill request', 'I need a refill for: '),
                ('Missed dose', 'I missed a dose of: '),
                ('Dose question', 'I have a question about the dose of: '),
              ]);

    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: AppSpacing.xs),
        itemBuilder: (ctx, i) {
          final (label, template) = items[i];
          return ActionChip(
            visualDensity: VisualDensity.compact,
            backgroundColor: isDark
                ? AppColors.darkSurfaceElevated
                : Colors.white.withValues(alpha: 0.9),
            side: BorderSide(color: accent.withValues(alpha: 0.30)),
            label: Text(
              label,
              style: TextStyle(
                color: isDark ? AppColors.darkMintText : AppColors.primary,
                fontWeight: FontWeight.w600,
                fontSize: 12,
              ),
            ),
            onPressed: () => onPick(template),
          );
        },
      ),
    );
  }
}

class _MessageTickIcon extends StatelessWidget {
  const _MessageTickIcon({
    required this.state,
    required this.isArabic,
  });

  final CareMessageTickState state;
  final bool isArabic;

  @override
  Widget build(BuildContext context) {
    final (IconData icon, Color color, String semantics) = switch (state) {
      CareMessageTickState.pending => (
          Icons.access_time_rounded,
          Colors.white.withValues(alpha: 0.72),
          isArabic ? 'بانتظار المزامنة' : 'Pending sync',
        ),
      CareMessageTickState.sent => (
          Icons.done_rounded,
          Colors.white.withValues(alpha: 0.80),
          isArabic ? 'تم الإرسال' : 'Sent',
        ),
      CareMessageTickState.delivered => (
          Icons.done_all_rounded,
          Colors.white.withValues(alpha: 0.82),
          isArabic ? 'تم التسليم' : 'Delivered',
        ),
      CareMessageTickState.read => (
          Icons.done_all_rounded,
          const Color(0xFF6EF3DF),
          isArabic ? 'تمت القراءة' : 'Read',
        ),
      CareMessageTickState.failed => (
          Icons.error_outline_rounded,
          const Color(0xFFFFB4AB),
          isArabic ? 'فشل الإرسال' : 'Failed to send',
        ),
    };

    return Semantics(
      label: semantics,
      child: Icon(icon, size: 14, color: color),
    );
  }
}
