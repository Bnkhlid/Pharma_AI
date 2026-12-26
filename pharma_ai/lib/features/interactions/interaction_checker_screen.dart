import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/interaction_model.dart';
import '../../models/saved_ai_models.dart';
import '../../services/firestore_service.dart';
import '../../services/functions_service.dart';
import '../../widgets/widgets.dart';
import '../auth/auth_provider.dart';
import '../history/saved_history_hub_screen.dart';

/// Drug Interaction Checker with large readable result boxes (severity header,
/// both medicines, what happens together, combined side effects, warnings,
/// recommendation / when to seek help, disclaimer) + Save/Copy/Share/Expand
/// and owner-only saved history.
class InteractionCheckerScreen extends StatefulWidget {
  const InteractionCheckerScreen({
    super.key,
    this.initialResult,
    this.initialSavedId,
    this.initialMedicines,
  });

  final DrugInteractionResult? initialResult;
  final String? initialSavedId;
  final List<String>? initialMedicines;

  @override
  State<InteractionCheckerScreen> createState() =>
      _InteractionCheckerScreenState();
}

class _InteractionCheckerScreenState extends State<InteractionCheckerScreen> {
  final _medInputController = TextEditingController();
  final List<String> _selectedMedicines = [];
  List<DrugInteractionResult> _results = [];
  final Set<int> _savedIndices = <int>{};
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.initialResult != null) {
      _selectedMedicines.addAll(widget.initialResult!.medicines);
      _results = [widget.initialResult!];
      if (widget.initialSavedId != null) {
        _savedIndices.add(0);
      }
    } else if (widget.initialMedicines != null) {
      for (final m in widget.initialMedicines!) {
        final clean = m.trim();
        if (clean.isNotEmpty && !_selectedMedicines.contains(clean)) {
          _selectedMedicines.add(clean);
        }
      }
    }
  }

  @override
  void dispose() {
    _medInputController.dispose();
    super.dispose();
  }

  void _addMedicine() {
    final value = _medInputController.text.trim();
    if (value.isEmpty) return;
    setState(() {
      if (!_selectedMedicines.contains(value)) {
        _selectedMedicines.add(value);
      }
      _medInputController.clear();
    });
  }

  Future<void> _checkInteractions() async {
    if (_selectedMedicines.length < 2 || _loading) return;
    final l10n = AppLocalizations.of(context);
    final lang = l10n.locale.languageCode;
    setState(() {
      _loading = true;
      _error = null;
      _savedIndices.clear();
    });
    try {
      final list = await context.read<FunctionsService>().checkDrugInteractions(
            medicines: _selectedMedicines,
            languageCode: lang,
          );
      if (!mounted) return;
      setState(() => _results = list);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = localizedAiError(e, l10n));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _saveResult(int index, DrugInteractionResult item) async {
    final uid = context.read<AppAuthProvider>().appUser?.uid ?? '';
    if (uid.isEmpty) return;
    final l10n = AppLocalizations.of(context);
    try {
      await context.read<FirestoreService>().saveInteraction(
            uid,
            SavedInteraction.fromResult(item),
          );
      if (!mounted) return;
      setState(() => _savedIndices.add(index));
      AppSnackBar.show(
        context,
        type: AppAlertType.success,
        message: l10n.isArabic
            ? 'تم حفظ نتيجة التفاعل في السجل'
            : 'Interaction result saved to history',
      );
    } catch (e) {
      if (!mounted) return;
      AppSnackBar.show(
        context,
        type: AppAlertType.error,
        message: localizedFirestoreError(e, l10n),
      );
    }
  }

  String _formatInteractionMarkdown(
    DrugInteractionResult item,
    AppLocalizations l10n,
  ) {
    final isAr = l10n.isArabic;
    final buf = StringBuffer();
    final medA = item.medicines.isNotEmpty ? item.medicines.first : 'Med A';
    final medB = item.medicines.length > 1 ? item.medicines[1] : 'Med B';

    buf.writeln(
      isAr
          ? '### ماذا يحدث معًا؟\n${item.summary}'
          : '### What Happens Together\n${item.summary}',
    );
    buf.writeln();

    if (item.sideEffectsMedA.isNotEmpty ||
        item.sideEffectsMedB.isNotEmpty ||
        item.combinedSideEffects.isNotEmpty) {
      buf.writeln(
        isAr ? '### الأعراض الجانبية المجمّعة' : '### Combined Side Effects',
      );
      if (item.sideEffectsMedA.isNotEmpty) {
        buf.writeln('**$medA:**');
        for (final s in item.sideEffectsMedA) {
          buf.writeln('* $s');
        }
        buf.writeln();
      }
      if (item.sideEffectsMedB.isNotEmpty) {
        buf.writeln('**$medB:**');
        for (final s in item.sideEffectsMedB) {
          buf.writeln('* $s');
        }
        buf.writeln();
      }
      if (item.combinedSideEffects.isNotEmpty) {
        buf.writeln(isAr ? '**مخاطر الجمع بينهما:**' : '**Combined Risks:**');
        for (final s in item.combinedSideEffects) {
          buf.writeln('* $s');
        }
        buf.writeln();
      }
    }

    if (item.warnings.isNotEmpty) {
      buf.writeln(isAr ? '### تحذيرات مهمة' : '### Warnings');
      for (final w in item.warnings) {
        buf.writeln('* $w');
      }
      buf.writeln();
    }

    if (item.clinicalGuidance.isNotEmpty) {
      buf.writeln(
        isAr
            ? '### ماذا تفعل؟\n${item.clinicalGuidance}'
            : '### What To Do\n${item.clinicalGuidance}',
      );
      buf.writeln();
    }

    if (item.whenToSeekHelp.isNotEmpty) {
      buf.writeln(
        isAr
            ? '### متى تطلب المساعدة الطبية فورًا؟\n${item.whenToSeekHelp}'
            : '### When To Seek Urgent Help\n${item.whenToSeekHelp}',
      );
      buf.writeln();
    }

    buf.writeln('---');
    buf.writeln(
      item.disclaimer.isNotEmpty ? item.disclaimer : l10n.aiDisclaimer,
    );
    return buf.toString().trim();
  }

  String _friendlyProvider(String provider) {
    switch (provider.toLowerCase()) {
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

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      appBar: PharmaGlassAppBar(
        centerTitle: false,
        title: Text(l10n.get('checkInteractions')),
        actions: [
          IconButton(
            tooltip: l10n.isArabic ? 'المحفوظات والسجل' : 'Saved / History',
            icon: const Icon(Icons.history_rounded),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SavedHistoryHubScreen(initialTab: 1),
                ),
              );
            },
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.lg + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            PharmaSubtleAiNotice(message: l10n.aiDisclaimer),
            const SizedBox(height: AppSpacing.sm),
            Row(
              children: [
                Expanded(
                  child: PharmaTextField(
                    controller: _medInputController,
                    label: l10n.tabMedicines,
                    hint: 'Warfarin, Aspirin...',
                  ),
                ),
                const SizedBox(width: AppSpacing.xs),
                Padding(
                  padding: const EdgeInsets.only(top: AppSpacing.lg),
                  child: SizedBox(
                    height: 52,
                    width: 52,
                    child: IconButton.filled(
                      onPressed: _addMedicine,
                      icon: const Icon(Icons.add_rounded),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Wrap(
              spacing: AppSpacing.xs,
              runSpacing: AppSpacing.xs,
              children: _selectedMedicines
                  .map(
                    (med) => Chip(
                      label: Text(med),
                      onDeleted: () =>
                          setState(() => _selectedMedicines.remove(med)),
                    ),
                  )
                  .toList(),
            ),
            const SizedBox(height: AppSpacing.md),
            PharmaPrimaryButton(
              label: l10n.get('checkInteractions'),
              isLoading: _loading,
              onPressed:
                  _selectedMedicines.length >= 2 ? _checkInteractions : null,
            ),
            const SizedBox(height: AppSpacing.lg),
            if (_loading)
              const PharmaLoadingView()
            else if (_error != null)
              PharmaErrorView(
                message: _error,
                onRetry: _checkInteractions,
              )
            else if (_results.isEmpty)
              PharmaEmptyView(
                icon: Icons.compare_arrows_rounded,
                title: l10n.get('checkInteractions'),
                subtitle: l10n.aiDisclaimer,
              )
            else
              ...List.generate(_results.length, (i) {
                final item = _results[i];
                final sevColor = switch (item.severity) {
                  InteractionSeverity.severe => AppColors.danger,
                  InteractionSeverity.moderate => AppColors.warning,
                  InteractionSeverity.mild => AppColors.success,
                };
                final sevSoft = switch (item.severity) {
                  InteractionSeverity.severe =>
                    isDark ? AppColors.darkDangerSoft : AppColors.dangerSoft,
                  InteractionSeverity.moderate =>
                    isDark ? AppColors.darkWarningSoft : AppColors.warningSoft,
                  InteractionSeverity.mild =>
                    isDark ? AppColors.darkSuccessSoft : AppColors.successSoft,
                };
                final sevLabel = switch (item.severity) {
                  InteractionSeverity.severe => l10n.severitySevere,
                  InteractionSeverity.moderate => l10n.severityModerate,
                  InteractionSeverity.mild => l10n.severityMild,
                };
                final md = _formatInteractionMarkdown(item, l10n);
                final isSaved = _savedIndices.contains(i);

                return Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.md),
                  child: PharmaResultBox(
                    title: item.medicines.join(' + '),
                    markdownBody: md,
                    shareText: '${item.medicines.join(' + ')} [$sevLabel]\n\n$md',
                    providerBadge: _friendlyProvider(item.provider),
                    isSaved: isSaved,
                    onSave: () => _saveResult(i, item),
                    borderColor: sevColor.withValues(alpha: 0.6),
                    backgroundColor: sevSoft,
                    header: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: sevColor,
                            borderRadius:
                                BorderRadius.circular(AppSpacing.radiusPill),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.warning_amber_rounded,
                                size: 15,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 4),
                              Text(
                                sevLabel.toUpperCase(),
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        Expanded(
                          child: Text(
                            item.medicines.join(' + '),
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}
