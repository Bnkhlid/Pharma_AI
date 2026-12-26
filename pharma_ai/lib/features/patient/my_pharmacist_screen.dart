import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/care_chat_model.dart';
import '../../models/invite_code_model.dart';
import '../../models/patient_model.dart';
import '../../services/firestore_service.dart';
import '../../widgets/widgets.dart';
import '../auth/auth_provider.dart';
import '../chat/care_chat_screen.dart';
import '../notifications/notifications_screen.dart';
import 'invite_qr_scanner_screen.dart';

/// Patient screen to link/unlink a pharmacist via single-use invite code,
/// view linked pharmacist details, open Care Chat (with unread badge), and alerts.
class MyPharmacistScreen extends StatefulWidget {
  const MyPharmacistScreen({super.key});

  @override
  State<MyPharmacistScreen> createState() => _MyPharmacistScreenState();
}

class _MyPharmacistScreenState extends State<MyPharmacistScreen> {
  final _codeCtrl = TextEditingController();
  bool _busy = false;
  String? _feedback;
  bool _isError = false;

  @override
  void dispose() {
    _codeCtrl.dispose();
    super.dispose();
  }

  String _mapInviteError(Object error, AppLocalizations l10n) {
    final msg = error.toString();
    if (msg.contains('INVALID_CODE')) return l10n.get('codeInvalidError');
    if (msg.contains('CODE_NOT_FOUND')) return l10n.get('codeNotFoundError');
    if (msg.contains('CODE_USED')) return l10n.get('codeUsedError');
    if (msg.contains('CODE_EXPIRED')) return l10n.get('codeExpiredError');
    return localizedFirestoreError(error, l10n);
  }

  Future<void> _link() async {
    final patient = context.read<AppAuthProvider>().appUser;
    if (patient == null || _busy) return;
    final l10n = AppLocalizations.of(context);
    setState(() {
      _busy = true;
      _feedback = null;
      _isError = false;
    });
    try {
      await context.read<FirestoreService>().linkPatientWithCode(
            patient: patient,
            rawCode: _codeCtrl.text,
          );
      if (!mounted) return;
      _codeCtrl.clear();
      setState(() {
        _feedback = l10n.get('linkedSuccess');
        _isError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _feedback = _mapInviteError(e, l10n);
        _isError = true;
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _scanQrAndLink() async {
    if (_busy) return;
    final l10n = AppLocalizations.of(context);
    final scanned = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => const InviteQrScannerScreen(),
      ),
    );
    if (!mounted || scanned == null || scanned.trim().isEmpty) return;
    final parsed = InviteCode.parseQrPayload(scanned);
    if (parsed == null) {
      setState(() {
        _feedback = l10n.get('qrInvalidError');
        _isError = true;
      });
      return;
    }
    _codeCtrl.text = parsed;
    await _link();
  }

  Future<void> _unlink(String patientUid) async {
    final l10n = AppLocalizations.of(context);
    final confirm = await AppDialog.confirm(
      context,
      isDestructive: true,
      icon: Icons.link_off_rounded,
      title: l10n.get('unlinkConfirmTitle'),
      message: l10n.get('unlinkConfirmBody'),
      confirmLabel: l10n.get('unlinkPharmacist'),
      cancelLabel: l10n.cancel,
    );
    if (!confirm || !mounted) return;
    setState(() => _busy = true);
    try {
      await context.read<FirestoreService>().unlinkPatient(
            patientId: patientUid,
          );
      if (mounted) {
        setState(() {
          _feedback = null;
          _isError = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _feedback = localizedFirestoreError(e, l10n);
          _isError = true;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final user = context.watch<AppAuthProvider>().appUser;
    final uid = user?.uid ?? '';
    final firestore = context.read<FirestoreService>();

    return Scaffold(
      appBar: PharmaGlassAppBar(
        centerTitle: false,
        title: Text(l10n.get('myPharmacist')),
      ),
      body: SafeArea(
        top: false,
        child: StreamBuilder<PatientProfile?>(
          stream: firestore.watchMyPatientProfile(uid),
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting &&
                !snapshot.hasData &&
                !snapshot.hasError) {
              return PharmaLoadingTimeout(
                onRetry: () {
                  firestore.invalidateStream('myPatientProfile:$uid');
                  setState(() {});
                },
              );
            }
            if (snapshot.hasError) {
              return PharmaErrorView(
                message: localizedFirestoreError(snapshot.error, l10n),
                onRetry: () {
                  firestore.invalidateStream('myPatientProfile:$uid');
                  setState(() {});
                },
              );
            }

            final profile = snapshot.data;
            final isLinked = profile != null && profile.isLinked;

            return ListView(
              padding: EdgeInsets.fromLTRB(
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.md,
                AppSpacing.xl + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                if (_feedback != null) ...[
                  MedicalSafetyBanner(
                    message: _feedback!,
                    icon: _isError
                        ? Icons.error_outline_rounded
                        : Icons.check_circle_outline_rounded,
                    type: _isError ? AppAlertType.error : AppAlertType.success,
                  ),
                  const SizedBox(height: AppSpacing.md),
                ],
                if (!isLinked)
                  PharmaGlassSurface(
                    useBlur: true,
                    creamTint: true,
                    borderRadius: AppSpacing.radiusCard,
                    padding: const EdgeInsets.all(AppSpacing.xl),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Icon(
                          Icons.local_pharmacy_outlined,
                          size: 56,
                          color: AppColors.primary,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Text(
                          l10n.get('unlinkedEmptyTitle'),
                          style: Theme.of(context).textTheme.headlineSmall,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: AppSpacing.xs),
                        Text(
                          l10n.get('unlinkedEmptySubtitle'),
                          style: Theme.of(context).textTheme.bodyMedium,
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        PharmaTextField(
                          controller: _codeCtrl,
                          label: l10n.get('enterInviteCode'),
                          prefixIcon: Icons.vpn_key_outlined,
                        ),
                        const SizedBox(height: AppSpacing.md),
                        PharmaPrimaryButton(
                          label: l10n.get('linkPharmacist'),
                          isLoading: _busy,
                          icon: Icons.link_rounded,
                          onPressed: _link,
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        PharmaSecondaryButton(
                          label: l10n.get('scanQrCode'),
                          icon: Icons.qr_code_scanner_rounded,
                          onPressed: _busy ? null : _scanQrAndLink,
                        ),
                      ],
                    ),
                  )
                else ...[
                  PharmaGlassSurface(
                    useBlur: true,
                    creamTint: true,
                    borderRadius: AppSpacing.radiusCard,
                    padding: const EdgeInsets.all(AppSpacing.lg),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            CircleAvatar(
                              radius: 28,
                              backgroundColor:
                                  AppColors.primary.withValues(alpha: 0.14),
                              child: const Icon(
                                Icons.medical_services_rounded,
                                color: AppColors.primary,
                                size: 28,
                              ),
                            ),
                            const SizedBox(width: AppSpacing.md),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    profile.assignedPharmacistName.isNotEmpty
                                        ? profile.assignedPharmacistName
                                        : l10n.pharmacist,
                                    style:
                                        Theme.of(context).textTheme.titleLarge,
                                  ),
                                  if (profile.assignedPharmacyName.isNotEmpty)
                                    Text(
                                      profile.assignedPharmacyName,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium,
                                    ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: AppSpacing.lg),
                        StreamBuilder<CareThread?>(
                          stream: firestore.watchCareThread(
                            CareThread.threadIdFor(
                              profile.assignedPharmacistId,
                              uid,
                            ),
                          ),
                          builder: (context, threadSnap) {
                            final unread =
                                threadSnap.data?.unreadByPatient ?? 0;
                            return PharmaPrimaryButton(
                              label: unread > 0
                                  ? '${l10n.get('careChat')} ($unread)'
                                  : l10n.get('careChat'),
                              icon: Icons.chat_bubble_outline_rounded,
                              onPressed: () {
                                Navigator.of(context).push(
                                  MaterialPageRoute<void>(
                                    builder: (_) => CareChatScreen(
                                      pharmacistId:
                                          profile.assignedPharmacistId,
                                      patientId: uid,
                                      pharmacistName:
                                          profile.assignedPharmacistName,
                                      patientName: user?.name ?? profile.name,
                                      pharmacyName:
                                          profile.assignedPharmacyName,
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                        ),
                        const SizedBox(height: AppSpacing.sm),
                        PharmaSecondaryButton(
                          label: l10n.get('notifications'),
                          icon: Icons.notifications_outlined,
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (_) => const NotificationsScreen(),
                              ),
                            );
                          },
                        ),
                        const SizedBox(height: AppSpacing.md),
                        Center(
                          child: TextButton.icon(
                            onPressed: _busy ? null : () => _unlink(uid),
                            icon: const Icon(
                              Icons.link_off_rounded,
                              color: AppColors.danger,
                            ),
                            label: Text(
                              l10n.get('unlinkPharmacist'),
                              style: const TextStyle(color: AppColors.danger),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}
