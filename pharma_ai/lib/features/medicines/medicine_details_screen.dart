import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/ai_conversation_model.dart';
import '../../models/medicine_model.dart';
import '../../models/patient_model.dart';
import '../../services/firestore_service.dart';
import '../../widgets/widgets.dart';
import '../ai_assistant/ai_assistant_screen.dart';
import '../auth/auth_provider.dart';
import '../chat/care_chat_screen.dart';
import '../patient/medication_form_sheet.dart';
import 'medicine_form_sheet.dart';

/// Medicine Details screen clearly separating General Information from Safety & Clinical Warnings.
class MedicineDetailsScreen extends StatelessWidget {
  const MedicineDetailsScreen({super.key, required this.medicine});

  final Medicine medicine;

  Future<void> _confirmDelete(BuildContext context, Medicine current) async {
    final l10n = AppLocalizations.of(context);
    final confirmed = await AppDialog.confirm(
      context,
      isDestructive: true,
      icon: Icons.delete_outline_rounded,
      title: l10n.get('deleteMedicine'),
      message: l10n.get('confirmDelete'),
      confirmLabel: l10n.get('delete'),
      cancelLabel: l10n.cancel,
    );
    if (confirmed && context.mounted) {
      await context.read<FirestoreService>().deleteMedicine(current.id);
      if (context.mounted) Navigator.pop(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isArabic = l10n.isArabic;
    final auth = context.watch<AppAuthProvider>();
    final isPharmacist = auth.appUser?.isPharmacist ?? false;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return StreamBuilder<List<Medicine>>(
      stream: context.read<FirestoreService>().watchMedicines(),
      builder: (context, snapshot) {
        final current = (snapshot.data ?? const <Medicine>[]).firstWhere(
          (m) => m.id == medicine.id,
          orElse: () => medicine,
        );

        return Scaffold(
          appBar: PharmaGlassAppBar(
            centerTitle: false,
            title: Text(current.localizedName(l10n.isArabic)),
            actions: [
              if (isPharmacist) ...[
                IconButton(
                  tooltip: l10n.get('edit'),
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () =>
                      showMedicineFormSheet(context, existing: current),
                ),
                IconButton(
                  tooltip: l10n.get('delete'),
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () => _confirmDelete(context, current),
                ),
              ],
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.md,
              AppSpacing.md,
              AppSpacing.md,
              40,
            ),
            children: [
              // Frosted cream-tinted hero glass card with medicine visual
              PharmaGlassSurface(
                useBlur: true,
                creamTint: true,
                borderRadius: AppSpacing.radiusCardLg,
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 80,
                          height: 80,
                          decoration: BoxDecoration(
                            color: isDark
                                ? Colors.white.withValues(alpha: 0.12)
                                : Colors.white.withValues(alpha: 0.85),
                            borderRadius: BorderRadius.circular(
                              AppSpacing.radiusCardMin - 4,
                            ),
                            border: Border.all(
                              color: isDark
                                  ? AppColors.darkBorder
                                  : AppColors.lightBorder,
                            ),
                          ),
                          child: Center(
                            child: Transform.rotate(
                              angle: -0.45,
                              child: Icon(
                                Icons.medication_rounded,
                                size: 44,
                                color: isDark
                                    ? AppColors.darkAccent
                                    : AppColors.primary,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: AppSpacing.md),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                current.localizedName(l10n.isArabic),
                                style: Theme.of(context)
                                    .textTheme
                                    .headlineMedium,
                              ),
                              if (current.genericName.isNotEmpty ||
                                  (l10n.isArabic &&
                                      current.nameAr.isNotEmpty)) ...[
                                const SizedBox(height: AppSpacing.xxs),
                                Text(
                                  (l10n.isArabic && current.nameAr.isNotEmpty)
                                      ? (current.genericName.isNotEmpty
                                          ? '${current.name} • ${current.genericName}'
                                          : current.name)
                                      : current.genericName,
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              ],
                              const SizedBox(height: AppSpacing.sm),
                              Wrap(
                                spacing: AppSpacing.xs,
                                runSpacing: AppSpacing.xs,
                                children: [
                                  if (current.strength.isNotEmpty ||
                                      current.dosageForm.isNotEmpty)
                                    _HeroPill(
                                      label:
                                          '${current.strength} ${current.dosageForm}'
                                              .trim(),
                                    ),
                                  if (current.category.isNotEmpty)
                                    _HeroPill(
                                      label: current
                                          .localizedCategory(l10n.isArabic),
                                    ),
                                  if (current.requiresPrescription)
                                    _HeroPill(
                                      label: l10n.get('rxBadgeFull'),
                                      color: AppColors.warning,
                                      textColor: AppColors.lightPrimaryText,
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (current.requiresPrescription ||
                  current.category.toLowerCase() == 'psychiatry') ...[
                const SizedBox(height: AppSpacing.md),
                PharmacyPrescriptionLabel(
                  isPsychiatry: current.category.toLowerCase() == 'psychiatry',
                ),
              ],
              const SizedBox(height: AppSpacing.lg),

              // Section 1: General Information
              Text(
                l10n.get('generalInfo'),
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: isDark
                          ? AppColors.darkAccent
                          : AppColors.primary,
                    ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (current.activeIngredient.isNotEmpty)
                        _InfoRow(
                          icon: Icons.science_outlined,
                          label: l10n.get('activeIngredient'),
                          value: current.activeIngredient,
                        ),
                      if (current.localizedUses(l10n.isArabic).isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.md),
                        _InfoRow(
                          icon: Icons.medical_information_outlined,
                          label: l10n.get('uses'),
                          value: current.localizedUses(l10n.isArabic),
                        ),
                      ],
                      if (current.displayDosageForms.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.md),
                        _InfoRow(
                          icon: Icons.medication_liquid_outlined,
                          label: l10n.get('dosageForms'),
                          value: current.displayDosageForms.join(' • '),
                        ),
                      ],
                      if (current.displayCommonStrengths.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.md),
                        _InfoRow(
                          icon: Icons.scale_outlined,
                          label: l10n.get('commonStrengths'),
                          value: current.displayCommonStrengths.join(' • '),
                          forceLtrValue: true,
                        ),
                      ],
                      if (current.storageInstructions.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.md),
                        _InfoRow(
                          icon: Icons.thermostat_outlined,
                          label: l10n.get('storageInstructions'),
                          value: isArabic && current.storageAr.isNotEmpty ? current.storageAr : current.storageInstructions,
                        ),
                      ],
                      if (current.dataSource.isNotEmpty || (isArabic && current.dataSourceAr.isNotEmpty)) ...[
                        const SizedBox(height: AppSpacing.md),
                        _InfoRow(
                          icon: Icons.verified_outlined,
                          label: l10n.get('dataSource'),
                          value: isArabic ? current.dataSourceAr : current.dataSource,
                        ),
                      ],
                      if (current.lastReviewed.isNotEmpty) ...[
                        const SizedBox(height: AppSpacing.md),
                        _InfoRow(
                          icon: Icons.event_available_outlined,
                          label: l10n.get('lastReviewed'),
                          value: current.lastReviewed,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: AppSpacing.lg),

              // Section 2: Safety & Clinical Warnings (clearly separated)
              Text(
                l10n.get('safetyWarnings'),
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: AppColors.danger,
                    ),
              ),
              const SizedBox(height: AppSpacing.sm),
              Container(
                padding: const EdgeInsets.all(AppSpacing.lg),
                decoration: BoxDecoration(
                  color:
                      isDark ? AppColors.darkDangerSoft : AppColors.dangerSoft,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusCard),
                  border: Border.all(
                    color: AppColors.danger.withValues(alpha: 0.45),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _BulletGroup(
                      icon: Icons.warning_amber_rounded,
                      color: AppColors.warning,
                      title: l10n.get('warningsTitle'),
                      items: isArabic && current.warningsAr.isNotEmpty ? current.warningsAr : current.warnings,
                    ),
                    if (current.contraindications.isNotEmpty || (isArabic && current.contraindicationsAr.isNotEmpty)) ...[
                      const SizedBox(height: AppSpacing.md),
                      _BulletGroup(
                        icon: Icons.block_rounded,
                        color: AppColors.danger,
                        title: l10n.get('contraindicationsTitle'),
                        items: isArabic && current.contraindicationsAr.isNotEmpty ? current.contraindicationsAr : current.contraindications,
                      ),
                    ],
                    if (current.sideEffects.isNotEmpty || (isArabic && current.sideEffectsAr.isNotEmpty)) ...[
                      const SizedBox(height: AppSpacing.md),
                      _BulletGroup(
                        icon: Icons.info_outline_rounded,
                        color: Theme.of(context).colorScheme.primary,
                        title: l10n.get('sideEffectsTitle'),
                        items: isArabic && current.sideEffectsAr.isNotEmpty ? current.sideEffectsAr : current.sideEffects,
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: AppSpacing.md),
              PharmaSubtleAiNotice(message: l10n.aiDisclaimer),
              const SizedBox(height: AppSpacing.lg),
              if (!isPharmacist) ...[
                PharmaPrimaryButton(
                  label: l10n.get('addToMyMedications'),
                  icon: Icons.add_circle_outline_rounded,
                  onPressed: () {
                    final uid = auth.appUser?.uid ?? '';
                    if (uid.isEmpty) return;
                    showMedicationFormSheet(
                      context,
                      patientId: uid,
                      initialCatalogMedicine: current,
                    );
                  },
                ),
                const SizedBox(height: AppSpacing.sm),
                PharmaSecondaryButton(
                  label: l10n.get('askAiAboutMedicine'),
                  icon: Icons.auto_awesome_outlined,
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => AiAssistantScreen(
                          initialMedicineContext:
                              MedicineAiContext.fromMedicine(current),
                        ),
                      ),
                    );
                  },
                ),
                const SizedBox(height: AppSpacing.sm),
                StreamBuilder<PatientProfile?>(
                  stream: context
                      .read<FirestoreService>()
                      .watchMyPatientProfile(auth.appUser?.uid ?? ''),
                  builder: (ctx, pSnap) {
                    final profile = pSnap.data;
                    if (profile == null || !profile.isLinked) {
                      return const SizedBox.shrink();
                    }
                    final medTitle = current.localizedName(isArabic);
                    final medMeta = [current.strength, current.dosageForm]
                        .where((e) => e.trim().isNotEmpty)
                        .join(' ');
                    final draft = isArabic
                        ? 'ممكن أتأكد من تفاصيل دواء $medTitle${medMeta.isNotEmpty ? ' ($medMeta)' : ''} وهل مناسب لحالتي؟'
                        : 'Could you confirm details about $medTitle${medMeta.isNotEmpty ? ' ($medMeta)' : ''} and whether it suits my plan?';
                    return PharmaSecondaryButton(
                      label: isArabic
                          ? 'مشاركة مع الصيدلي في الشات'
                          : 'Share with pharmacist in chat',
                      icon: Icons.chat_bubble_outline_rounded,
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => CareChatScreen(
                              pharmacistId: profile.assignedPharmacistId,
                              patientId: auth.appUser!.uid,
                              pharmacistName: profile.assignedPharmacistName,
                              patientName: auth.appUser!.name,
                              pharmacyName: profile.assignedPharmacyName,
                              initialDraft: draft,
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ] else ...[
                StreamBuilder<List<PatientProfile>>(
                  stream: context
                      .read<FirestoreService>()
                      .watchAssignedPatients(auth.appUser?.uid ?? ''),
                  builder: (ctx, listSnap) {
                    final patients = listSnap.data ?? const <PatientProfile>[];
                    if (patients.isEmpty) return const SizedBox.shrink();
                    final medTitle = current.localizedName(isArabic);
                    final medMeta = [current.strength, current.dosageForm]
                        .where((e) => e.trim().isNotEmpty)
                        .join(' ');
                    final draft = isArabic
                        ? 'بخصوص دواء $medTitle${medMeta.isNotEmpty ? ' ($medMeta)' : ''}: '
                        : 'Regarding $medTitle${medMeta.isNotEmpty ? ' ($medMeta)' : ''}: ';
                    return PharmaSecondaryButton(
                      label: isArabic
                          ? 'مشاركة الدواء مع مريض في الشات'
                          : 'Share medicine with patient in chat',
                      icon: Icons.chat_bubble_outline_rounded,
                      onPressed: () async {
                        final picked = await showModalBottomSheet<PatientProfile>(
                          context: context,
                          useSafeArea: true,
                          backgroundColor:
                              isDark ? const Color(0xFF102A36) : Colors.white,
                          shape: const RoundedRectangleBorder(
                            borderRadius: BorderRadius.vertical(
                              top: Radius.circular(AppSpacing.radiusCard),
                            ),
                          ),
                          builder: (sCtx) => SafeArea(
                            top: false,
                            child: ListView(
                              shrinkWrap: true,
                              padding: const EdgeInsets.all(AppSpacing.md),
                              children: [
                                Text(
                                  isArabic ? 'اختر المريض' : 'Choose patient',
                                  style:
                                      Theme.of(sCtx).textTheme.titleLarge,
                                ),
                                const SizedBox(height: AppSpacing.xs),
                                ...patients.map(
                                  (p) => ListTile(
                                    leading: const Icon(Icons.person_rounded),
                                    title: Text(p.name),
                                    subtitle: p.email.isNotEmpty
                                        ? Text(p.email)
                                        : null,
                                    onTap: () => Navigator.pop(sCtx, p),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                        if (picked == null || !context.mounted) return;
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => CareChatScreen(
                              pharmacistId: auth.appUser!.uid,
                              patientId: picked.patientUid,
                              pharmacistName: auth.appUser!.name,
                              patientName: picked.name,
                              pharmacyName: auth.appUser!.pharmacyName ?? '',
                              initialDraft: draft,
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _HeroPill extends StatelessWidget {
  const _HeroPill({required this.label, this.color, this.textColor});

  final String label;
  final Color? color;
  final Color? textColor;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = color ??
        (isDark
            ? Colors.white.withValues(alpha: 0.14)
            : Colors.white.withValues(alpha: 0.85));
    final fg = textColor ??
        (color != null
            ? Colors.white
            : Theme.of(context).colorScheme.onSurface);

    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.sm,
        vertical: AppSpacing.xxs + 2,
      ),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
        border: color == null
            ? Border.all(
                color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
              )
            : null,
      ),
      child: Text(
        label,
        textDirection: RegExp(r'[\u0600-\u06FF]').hasMatch(label)
            ? null
            : TextDirection.ltr,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: fg,
              fontWeight: FontWeight.w700,
            ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    this.forceLtrValue = false,
  });

  final IconData icon;
  final String label;
  final String value;
  final bool forceLtrValue;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 22, color: Theme.of(context).colorScheme.secondary),
        const SizedBox(width: AppSpacing.sm),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(label, style: Theme.of(context).textTheme.bodySmall),
              const SizedBox(height: 2),
              Text(
                value,
                textDirection: forceLtrValue ? TextDirection.ltr : null,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BulletGroup extends StatelessWidget {
  const _BulletGroup({
    required this.icon,
    required this.color,
    required this.title,
    required this.items,
  });

  final IconData icon;
  final Color color;
  final String title;
  final List<String> items;

  @override
  Widget build(BuildContext context) {
    final textItems = items.isEmpty ? const ['Consult pharmacist/label'] : items;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: AppSpacing.xs),
            Text(title, style: Theme.of(context).textTheme.titleMedium),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        ...textItems.map(
          (item) => Padding(
            padding: const EdgeInsetsDirectional.only(
              start: AppSpacing.lg,
              bottom: 4,
            ),
            child: Text(
              '• $item',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
            ),
          ),
        ),
      ],
    );
  }
}
