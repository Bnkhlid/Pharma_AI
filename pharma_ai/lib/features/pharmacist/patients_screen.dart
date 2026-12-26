import 'dart:async';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../../core/core.dart';
import '../../models/care_chat_model.dart';
import '../../models/invite_code_model.dart';
import '../../models/medication_model.dart';
import '../../models/patient_model.dart';
import '../../models/user_model.dart';
import '../../services/firestore_service.dart';
import '../../services/offline_outbox_service.dart';
import '../../widgets/widgets.dart';
import '../auth/auth_provider.dart';
import '../chat/care_chat_screen.dart';
import 'patient_report_screen.dart';

/// Opens a sheet to generate, view, copy, and revoke single-use invite codes.
Future<void> showInviteCodeSheet(
  BuildContext context, {
  required AppUser pharmacist,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: isDark ? const Color(0xFF102A36) : Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppSpacing.radiusCard),
      ),
    ),
    builder: (ctx) => _InviteCodeSheet(pharmacist: pharmacist),
  );
}

/// Opens a sheet allowing the linked pharmacist to send a patient alert.
Future<void> showSendAlertSheet(
  BuildContext context, {
  required AppUser pharmacist,
  required PatientProfile patient,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: isDark ? const Color(0xFF102A36) : Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(AppSpacing.radiusCard),
      ),
    ),
    builder: (ctx) => _SendAlertSheet(pharmacist: pharmacist, patient: patient),
  );
}

class _InviteCodeSheet extends StatefulWidget {
  const _InviteCodeSheet({required this.pharmacist});

  final AppUser pharmacist;

  @override
  State<_InviteCodeSheet> createState() => _InviteCodeSheetState();
}

class _InviteCodeSheetState extends State<_InviteCodeSheet> {
  bool _generating = false;
  String? _latestCode;
  String? _error;

  Future<void> _generate() async {
    if (_generating) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _generating = true;
      _error = null;
    });
    try {
      final invite = await context.read<FirestoreService>().generateInviteCode(
            pharmacist: widget.pharmacist,
            validHours: 72,
          );
      if (!mounted) return;
      setState(() => _latestCode = invite.code);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = localizedFirestoreError(e, l10n));
    } finally {
      if (mounted) setState(() => _generating = false);
    }
  }

  Future<void> _copy(String code) async {
    final l10n = AppLocalizations.of(context);
    await Clipboard.setData(ClipboardData(text: code));
    if (!mounted) return;
    AppSnackBar.show(
      context,
      type: AppAlertType.success,
      message: l10n.get('inviteCodeCopied'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final firestore = context.read<FirestoreService>();
    final fmt = DateFormat.yMMMd(l10n.locale.languageCode).add_jm();

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          MediaQuery.viewInsetsOf(context).bottom + AppSpacing.lg,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.get('generateInviteCode'),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                l10n.get('inviteCodeHint'),
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: AppSpacing.md),
              if (_error != null) ...[
                MedicalSafetyBanner(
                  message: _error!,
                  icon: Icons.error_outline_rounded,
                  isWarning: true,
                ),
                const SizedBox(height: AppSpacing.sm),
              ],
              if (_latestCode != null) ...[
                Container(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(AppSpacing.radiusCardMin),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.30),
                    ),
                  ),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(AppSpacing.sm),
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(AppSpacing.radiusMd),
                        ),
                        child: QrImageView(
                          data: InviteCode.encodeQrPayload(_latestCode!),
                          version: QrVersions.auto,
                          size: 184,
                          backgroundColor: Colors.white,
                          eyeStyle: const QrEyeStyle(
                            eyeShape: QrEyeShape.square,
                            color: AppColors.primary,
                          ),
                          dataModuleStyle: const QrDataModuleStyle(
                            dataModuleShape: QrDataModuleShape.square,
                            color: AppColors.primary,
                          ),
                        ),
                      ),
                      const SizedBox(height: AppSpacing.xs),
                      Text(
                        l10n.get('qrShowCodeHint'),
                        style: Theme.of(context).textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: AppSpacing.sm),
                      Row(
                        children: [
                          Expanded(
                            child: SelectableText(
                              _latestCode!,
                              textAlign: TextAlign.center,
                              style: Theme.of(context)
                                  .textTheme
                                  .headlineMedium
                                  ?.copyWith(
                                    letterSpacing: 3,
                                    color: AppColors.primary,
                                    fontWeight: FontWeight.w700,
                                  ),
                            ),
                          ),
                          IconButton(
                            tooltip: l10n.get('inviteCodeCopied'),
                            icon: const Icon(Icons.copy_rounded),
                            onPressed: () => _copy(_latestCode!),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              PharmaPrimaryButton(
                label: l10n.get('generateInviteCode'),
                icon: Icons.vpn_key_outlined,
                isLoading: _generating,
                onPressed: _generate,
              ),
              const SizedBox(height: AppSpacing.lg),
              Text(
                l10n.get('activeInviteCodes'),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: AppSpacing.xs),
              StreamBuilder<List<InviteCode>>(
                stream: firestore.watchInviteCodes(widget.pharmacist.uid),
                builder: (context, snap) {
                  final codes = snap.data ?? const <InviteCode>[];
                  if (codes.isEmpty) {
                    return Text(
                      '—',
                      style: Theme.of(context).textTheme.bodyMedium,
                    );
                  }
                  return Column(
                    children: codes.take(8).map((c) {
                      final status = c.used
                          ? l10n.get('usedLabel')
                          : (c.isExpired
                              ? l10n.get('expiredLabel')
                              : '${l10n.get('expiresIn')}: ${fmt.format(c.expiresAt)}');
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          c.code,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            letterSpacing: 1.5,
                          ),
                        ),
                        subtitle: Text(status),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (c.isUsable) ...[
                              IconButton(
                                tooltip: l10n.get('scanQrCode'),
                                icon: const Icon(Icons.qr_code_2_rounded, size: 20),
                                onPressed: () => setState(() => _latestCode = c.code),
                              ),
                              IconButton(
                                icon: const Icon(Icons.copy_rounded, size: 18),
                                onPressed: () => _copy(c.code),
                              ),
                            ],
                            IconButton(
                              icon: const Icon(
                                Icons.delete_outline_rounded,
                                size: 18,
                                color: AppColors.danger,
                              ),
                              onPressed: () =>
                                  firestore.deleteInviteCode(c.code),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SendAlertSheet extends StatefulWidget {
  const _SendAlertSheet({required this.pharmacist, required this.patient});

  final AppUser pharmacist;
  final PatientProfile patient;

  @override
  State<_SendAlertSheet> createState() => _SendAlertSheetState();
}

class _SendAlertSheetState extends State<_SendAlertSheet> {
  final _titleCtrl = TextEditingController();
  final _bodyCtrl = TextEditingController();
  bool _sending = false;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    if (_titleCtrl.text.trim().isEmpty || _bodyCtrl.text.trim().isEmpty) return;
    final l10n = AppLocalizations.of(context);
    setState(() => _sending = true);
    try {
      final targetPatientId = widget.patient.patientUid.isNotEmpty
          ? widget.patient.patientUid
          : widget.patient.id;
      final outcome = await context
          .read<FirestoreService>()
          .sendPharmacistAlertWithStatus(
            pharmacist: widget.pharmacist,
            patientId: targetPatientId,
            title: _titleCtrl.text,
            body: _bodyCtrl.text,
          )
          .timeout(const Duration(seconds: 12));
      if (!mounted) return;
      final nav = Navigator.of(context);
      final hostContext = nav.context;
      nav.pop();
      if (hostContext.mounted) {
        if (outcome == OutboxOpOutcome.synced) {
          AppSnackBar.show(
            hostContext,
            type: AppAlertType.success,
            message: l10n.get('alertSent'),
          );
        } else {
          AppSnackBar.show(
            hostContext,
            type: AppAlertType.info,
            message: l10n.get('savedLocallyWillSync'),
            duration: const Duration(seconds: 5),
          );
        }
      }
    } catch (e) {
      debugPrint('[PatientsScreen] sendPharmacistAlert error: $e');
      if (!mounted) return;
      showFirestoreErrorToast(context, e, l10n);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.lg,
          AppSpacing.lg,
          AppSpacing.lg,
          MediaQuery.viewInsetsOf(context).bottom + AppSpacing.lg,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '${l10n.get('sendAlert')} • ${widget.patient.name}',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: AppSpacing.md),
              PharmaTextField(
                controller: _titleCtrl,
                label: l10n.get('alertTitle'),
              ),
              const SizedBox(height: AppSpacing.sm),
              PharmaTextField(
                controller: _bodyCtrl,
                label: l10n.get('alertBody'),
                maxLines: 3,
              ),
              const SizedBox(height: AppSpacing.md),
              PharmaPrimaryButton(
                label: l10n.get('sendAlert'),
                icon: Icons.send_rounded,
                isLoading: _sending,
                onPressed: _send,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Pharmacist's linked patients list with invite code generation, unread chat badges,
/// patient adherence reports, care chat, send alert, and unlink/remove actions.
class PatientsScreen extends StatefulWidget {
  const PatientsScreen({super.key});

  @override
  State<PatientsScreen> createState() => _PatientsScreenState();
}

class _PatientsScreenState extends State<PatientsScreen> {
  final Set<String> _deliveredStamps = <String>{};

  Future<void> _removePatient(PatientProfile p) async {
    final l10n = AppLocalizations.of(context);
    final confirm = await AppDialog.confirm(
      context,
      isDestructive: true,
      icon: Icons.person_remove_outlined,
      title: l10n.get('removePatient'),
      message: l10n.get('removePatientConfirm'),
      confirmLabel: l10n.get('removePatient'),
      cancelLabel: l10n.cancel,
    );
    if (!confirm || !mounted) return;
    await context.read<FirestoreService>().unlinkPatient(
          patientId: p.patientUid,
        );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final pharmacist = context.watch<AppAuthProvider>().appUser;
    final pharmacistId = pharmacist?.uid ?? '';
    final firestore = context.read<FirestoreService>();

    return Scaffold(
      appBar: PharmaGlassAppBar(
        centerTitle: false,
        title: Text(l10n.tabPatients),
        actions: [
          if (pharmacist != null)
            IconButton(
              tooltip: l10n.get('generateInviteCode'),
              icon: const Icon(Icons.vpn_key_outlined),
              onPressed: () =>
                  showInviteCodeSheet(context, pharmacist: pharmacist),
            ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: StreamBuilder<List<PatientProfile>>(
          stream: firestore.watchAssignedPatients(pharmacistId),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData &&
                !snapshot.hasError) {
              return PharmaLoadingTimeout(
                onRetry: () {
                  firestore.invalidateStream('patients:$pharmacistId');
                  setState(() {});
                },
              );
            }
            if (snapshot.hasError) {
              return PharmaErrorView(
                message: localizedFirestoreError(snapshot.error, l10n),
                onRetry: () {
                  firestore.invalidateStream('patients:$pharmacistId');
                  setState(() {});
                },
              );
            }
            final patients = snapshot.data ?? const <PatientProfile>[];
            if (patients.isEmpty) {
              return PharmaEmptyView(
                icon: Icons.people_outline_rounded,
                title: l10n.get('noPatientsYet'),
                subtitle: l10n.get('inviteCodeHint'),
                actionLabel: l10n.get('generateInviteCode'),
                onAction: pharmacist == null
                    ? null
                    : () => showInviteCodeSheet(context, pharmacist: pharmacist),
              );
            }

            return ListView.separated(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.md,
                128 + MediaQuery.paddingOf(context).bottom,
              ),
              itemCount: patients.length,
              separatorBuilder: (_, _) =>
                  const SizedBox(height: AppSpacing.md),
              itemBuilder: (context, index) {
                final p = patients[index];
                final threadId =
                    CareThread.threadIdFor(pharmacistId, p.patientUid);
                return StreamBuilder<CareThread?>(
                  stream: firestore.watchCareThread(threadId),
                  builder: (context, threadSnap) {
                    final thread = threadSnap.data;
                    final unread = thread?.unreadByPharmacist ?? 0;
                    if (thread != null &&
                        unread > 0 &&
                        thread.lastMessageAt != null) {
                      final stamp =
                          '${thread.id}:${thread.lastMessageAt!.millisecondsSinceEpoch}';
                      final needsDelivered =
                          thread.lastDeliveredToPharmacistAt == null ||
                              thread.lastMessageAt!
                                  .isAfter(thread.lastDeliveredToPharmacistAt!);
                      if (needsDelivered && _deliveredStamps.add(stamp)) {
                        unawaited(
                          firestore
                              .markCareThreadDelivered(
                                threadId: threadId,
                                isPharmacist: true,
                                latestPeerMessageAt: thread.lastMessageAt,
                              )
                              .catchError((_) {}),
                        );
                      }
                    }
                    return PharmaGlassSurface(
                      borderRadius: AppSpacing.radiusCardMin,
                      padding: const EdgeInsets.all(AppSpacing.md),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              CircleAvatar(
                                backgroundColor:
                                    AppColors.primary.withValues(alpha: 0.14),
                                child: const Icon(
                                  Icons.person_rounded,
                                  color: AppColors.primary,
                                ),
                              ),
                              const SizedBox(width: AppSpacing.sm),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      p.name,
                                      style: Theme.of(context)
                                          .textTheme
                                          .titleMedium,
                                    ),
                                    if (p.email.isNotEmpty ||
                                        p.phone.isNotEmpty)
                                      Text(
                                        [p.email, p.phone]
                                            .where((e) => e.isNotEmpty)
                                            .join(' • '),
                                        style: Theme.of(context)
                                            .textTheme
                                            .bodySmall,
                                      ),
                                  ],
                                ),
                              ),
                              if (unread > 0)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 4,
                                  ),
                                  decoration: BoxDecoration(
                                    color: AppColors.danger,
                                    borderRadius: BorderRadius.circular(
                                      AppSpacing.radiusPill,
                                    ),
                                  ),
                                  child: Text(
                                    '$unread',
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: 11,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          if (p.allergies.isNotEmpty) ...[
                            const SizedBox(height: AppSpacing.sm),
                            Builder(
                              builder: (ctx) {
                                final isDark =
                                    Theme.of(ctx).brightness == Brightness.dark;
                                final chipBg = isDark
                                    ? const Color(0xFF3A1D22)
                                    : const Color(0xFFFEECEC);
                                final chipFg = isDark
                                    ? const Color(0xFFFCA5A5)
                                    : const Color(0xFFB42318);
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.warning_amber_rounded,
                                          size: 14,
                                          color: chipFg,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          l10n.isArabic
                                              ? 'الحساسية:'
                                              : 'Allergies:',
                                          style: Theme.of(ctx)
                                              .textTheme
                                              .labelSmall
                                              ?.copyWith(
                                                color: chipFg,
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: p.allergies
                                          .map(
                                            (a) => Chip(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              backgroundColor: chipBg,
                                              side: BorderSide(
                                                color: chipFg.withValues(
                                                  alpha: 0.35,
                                                ),
                                              ),
                                              label: Text(
                                                a,
                                                style: TextStyle(
                                                  color: chipFg,
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ),
                                          )
                                          .toList(),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ],
                          if (p.conditions.isNotEmpty) ...[
                            const SizedBox(height: AppSpacing.xs),
                            Builder(
                              builder: (ctx) {
                                final isDark =
                                    Theme.of(ctx).brightness == Brightness.dark;
                                final chipBg = isDark
                                    ? const Color(0xFF143544)
                                    : const Color(0xFFE7F5F2);
                                final chipFg = isDark
                                    ? AppColors.darkMintText
                                    : AppColors.primary;
                                return Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Icon(
                                          Icons.medical_information_outlined,
                                          size: 14,
                                          color: chipFg,
                                        ),
                                        const SizedBox(width: 4),
                                        Text(
                                          l10n.isArabic
                                              ? 'الأمراض المزمنة:'
                                              : 'Chronic conditions:',
                                          style: Theme.of(ctx)
                                              .textTheme
                                              .labelSmall
                                              ?.copyWith(
                                                color: chipFg,
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 4),
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: p.conditions
                                          .map(
                                            (c) => Chip(
                                              visualDensity:
                                                  VisualDensity.compact,
                                              backgroundColor: chipBg,
                                              side: BorderSide(
                                                color: chipFg.withValues(
                                                  alpha: 0.30,
                                                ),
                                              ),
                                              label: Text(
                                                c,
                                                style: TextStyle(
                                                  color: chipFg,
                                                  fontWeight: FontWeight.w600,
                                                  fontSize: 12,
                                                ),
                                              ),
                                            ),
                                          )
                                          .toList(),
                                    ),
                                  ],
                                );
                              },
                            ),
                          ],
                          const SizedBox(height: AppSpacing.xs),
                          StreamBuilder<List<PatientMedication>>(
                            stream:
                                firestore.watchPatientMedications(p.patientUid),
                            builder: (context, medSnap) {
                              if (!medSnap.hasData) {
                                return const SizedBox.shrink();
                              }
                              final meds = medSnap.data!;
                              final isDark = Theme.of(context).brightness ==
                                  Brightness.dark;
                              final fg = isDark
                                  ? AppColors.darkMintText
                                  : AppColors.primary;
                              return Padding(
                                padding: const EdgeInsets.only(
                                  top: AppSpacing.xs,
                                  bottom: AppSpacing.xs,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      Icons.medication_outlined,
                                      size: 14,
                                      color: fg,
                                    ),
                                    const SizedBox(width: 4),
                                    Text(
                                      l10n.isArabic
                                          ? 'الأدوية الحالية: ${meds.length}'
                                          : 'Active medications: ${meds.length}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .labelSmall
                                          ?.copyWith(
                                            color: fg,
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                          Wrap(
                            spacing: 4,
                            runSpacing: 4,
                            children: [
                              TextButton.icon(
                                icon: const Icon(Icons.analytics_outlined,
                                    size: 18),
                                label: Text(l10n.get('patientReport')),
                                onPressed: () {
                                  Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                      builder: (_) =>
                                          PatientReportScreen(patient: p),
                                    ),
                                  );
                                },
                              ),
                              if (pharmacist != null)
                                TextButton.icon(
                                  icon: const Icon(
                                    Icons.chat_bubble_outline_rounded,
                                    size: 18,
                                  ),
                                  label: Text(
                                    unread > 0
                                        ? '${l10n.get('careChat')} ($unread)'
                                        : l10n.get('careChat'),
                                  ),
                                  onPressed: () {
                                    Navigator.of(context).push(
                                      MaterialPageRoute<void>(
                                        builder: (_) => CareChatScreen(
                                          pharmacistId: pharmacist.uid,
                                          patientId: p.patientUid,
                                          pharmacistName: pharmacist.name,
                                          patientName: p.name,
                                          pharmacyName:
                                              pharmacist.pharmacyName ?? '',
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              if (pharmacist != null)
                                TextButton.icon(
                                  icon: const Icon(
                                    Icons.notification_add_outlined,
                                    size: 18,
                                  ),
                                  label: Text(l10n.get('sendAlert')),
                                  onPressed: () => showSendAlertSheet(
                                    context,
                                    pharmacist: pharmacist,
                                    patient: p,
                                  ),
                                ),
                              TextButton.icon(
                                icon: const Icon(
                                  Icons.link_off_rounded,
                                  size: 18,
                                  color: AppColors.danger,
                                ),
                                label: Text(
                                  l10n.get('removePatient'),
                                  style:
                                      const TextStyle(color: AppColors.danger),
                                ),
                                onPressed: () => _removePatient(p),
                              ),
                            ],
                          ),
                        ],
                      ),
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
}
