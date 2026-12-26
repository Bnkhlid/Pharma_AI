import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/medication_model.dart';
import '../../models/medicine_model.dart';
import '../../services/firestore_service.dart';
import '../../widgets/widgets.dart';

/// Bottom sheet allowing Patients to add or edit a personal medication,
/// either by picking from the Firestore Medicine Catalog or entering manually.
Future<void> showMedicationFormSheet(
  BuildContext context, {
  required String patientId,
  PatientMedication? existing,
  Medicine? initialCatalogMedicine,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _MedicationFormSheet(
      patientId: patientId,
      existing: existing,
      initialCatalogMedicine: initialCatalogMedicine,
    ),
  );
}

class _MedicationFormSheet extends StatefulWidget {
  const _MedicationFormSheet({
    required this.patientId,
    this.existing,
    this.initialCatalogMedicine,
  });

  final String patientId;
  final PatientMedication? existing;
  final Medicine? initialCatalogMedicine;

  @override
  State<_MedicationFormSheet> createState() => _MedicationFormSheetState();
}

class _MedicationFormSheetState extends State<_MedicationFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  late final TextEditingController _dosageCtrl;
  late final TextEditingController _freqCtrl;
  late final TextEditingController _instructionsCtrl;
  late final TextEditingController _qtyCtrl;

  bool _fromCatalog = true;
  String? _selectedMedicineId;
  late final String _sessionDocId;
  DateTime _startDate = DateTime.now();
  DateTime? _endDate;
  bool _saving = false;
  Stream<List<Medicine>>? _catalogStream;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    final c = widget.initialCatalogMedicine;
    _sessionDocId = (e != null && e.id.isNotEmpty)
        ? e.id
        : 'med_${widget.patientId}_${DateTime.now().microsecondsSinceEpoch}';
    _selectedMedicineId = e?.medicineId ?? c?.id;
    _fromCatalog = e == null;
    _nameCtrl = TextEditingController(text: e?.medicineName ?? c?.name ?? '');
    _dosageCtrl = TextEditingController(
      text: e?.dosage ??
          (c != null ? '${c.strength} ${c.dosageForm}'.trim() : ''),
    );
    _freqCtrl =
        TextEditingController(text: e?.frequency ?? 'Twice daily');
    _instructionsCtrl =
        TextEditingController(text: e?.instructions ?? 'After meals');
    _qtyCtrl = TextEditingController(
      text: (e?.remainingQuantity ?? 20).toString(),
    );
    _startDate = e?.startDate ?? DateTime.now();
    _endDate = e?.endDate;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _catalogStream ??= context.read<FirestoreService>().watchMedicines();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _dosageCtrl.dispose();
    _freqCtrl.dispose();
    _instructionsCtrl.dispose();
    _qtyCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate({required bool isStart}) async {
    final initial = isStart ? _startDate : (_endDate ?? _startDate);
    final picked = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2024),
      lastDate: DateTime(2035),
    );
    if (picked == null || !mounted) return;
    setState(() {
      if (isStart) {
        _startDate = picked;
      } else {
        _endDate = picked;
      }
    });
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final l10n = AppLocalizations.of(context);
    if (widget.patientId.isEmpty) {
      AppSnackBar.show(
        context,
        type: AppAlertType.error,
        message: l10n.get('authFriendlyError'),
      );
      return;
    }
    setState(() => _saving = true);
    try {
      final qty = int.tryParse(_qtyCtrl.text.trim()) ?? 20;
      await context.read<FirestoreService>().savePatientMedicationLocalFirst(
            PatientMedication(
              id: _sessionDocId,
              patientId: widget.patientId,
              medicineId: _selectedMedicineId,
              medicineName: _nameCtrl.text.trim(),
              dosage: _dosageCtrl.text.trim(),
              frequency: _freqCtrl.text.trim(),
              instructions: _instructionsCtrl.text.trim(),
              startDate: _startDate,
              endDate: _endDate,
              remainingQuantity: qty,
              refillThreshold: widget.existing?.refillThreshold ?? 5,
              isActive: widget.existing?.isActive ?? true,
              createdAt: widget.existing?.createdAt ?? DateTime.now(),
              updatedAt: DateTime.now(),
            ),
            isNew: widget.existing == null,
          );
      if (!mounted) return;
      final nav = Navigator.of(context);
      final hostContext = nav.context;
      nav.pop();
      if (hostContext.mounted) {
        AppSnackBar.show(
          hostContext,
          type: AppAlertType.info,
          message: l10n.get('savedLocallyWillSync'),
          duration: const Duration(seconds: 4),
        );
      }
    } catch (e) {
      debugPrint('[MedicationForm] savePatientMedication error: $e');
      if (!mounted) return;
      showFirestoreErrorToast(context, e, l10n);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final fmt = DateFormat.yMMMd(l10n.locale.languageCode);

    return Padding(
      padding: EdgeInsets.fromLTRB(
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.lg,
        AppSpacing.sheetBottomPadding(context, extra: AppSpacing.lg),
      ),
      child: SizedBox(width: double.infinity, child: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                l10n.get('addMedication'),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: AppSpacing.md),
              if (widget.existing == null) ...[
                SegmentedButton<bool>(
                  segments: [
                    ButtonSegment(
                      value: true,
                      label: Text(
                        l10n.get('fromCatalog'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    ButtonSegment(
                      value: false,
                      label: Text(
                        l10n.get('manualEntry'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                  selected: {_fromCatalog},
                  onSelectionChanged: (v) =>
                      setState(() => _fromCatalog = v.first),
                ),
                const SizedBox(height: AppSpacing.md),
              ],
              if (_fromCatalog && widget.existing == null)
                StreamBuilder<List<Medicine>>(
                  stream: _catalogStream,
                  builder: (context, snapshot) {
                    final catalog = snapshot.data ?? const <Medicine>[];
                    if (catalog.isEmpty) {
                      return const SizedBox.shrink();
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: catalog.any((m) => m.id == _selectedMedicineId)
                              ? _selectedMedicineId
                              : null,
                          decoration: InputDecoration(
                            labelText: l10n.get('fromCatalog'),
                          ),
                          selectedItemBuilder: (context) => catalog
                              .map(
                                (m) => Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: Text(
                                    '${m.name} (${m.strength})'.trim(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          items: catalog
                              .map(
                                (m) => DropdownMenuItem(
                                  value: m.id,
                                  child: Text(
                                    '${m.name} (${m.strength})'.trim(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (id) {
                            if (id == null) return;
                            final med = catalog.firstWhere((m) => m.id == id);
                            setState(() {
                              _selectedMedicineId = med.id;
                              _nameCtrl.text = med.name;
                              _dosageCtrl.text =
                                  '${med.strength} ${med.dosageForm}'.trim();
                            });
                          },
                        ),
                        const SizedBox(height: AppSpacing.sm),
                      ],
                    );
                  },
                ),
              PharmaTextField(
                controller: _nameCtrl,
                label: l10n.get('brandName'),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? l10n.get('brandName')
                    : null,
              ),
              const SizedBox(height: AppSpacing.sm),
              PharmaTextField(
                controller: _dosageCtrl,
                label: l10n.get('dosage'),
                validator: (v) => (v == null || v.trim().isEmpty)
                    ? l10n.get('dosage')
                    : null,
              ),
              const SizedBox(height: AppSpacing.sm),
              PharmaTextField(
                controller: _freqCtrl,
                label: l10n.get('frequency'),
              ),
              const SizedBox(height: AppSpacing.sm),
              PharmaTextField(
                controller: _instructionsCtrl,
                label: l10n.get('instructions'),
              ),
              const SizedBox(height: AppSpacing.sm),
              PharmaTextField(
                controller: _qtyCtrl,
                label: l10n.get('remainingQuantity'),
                keyboardType: TextInputType.number,
              ),
              const SizedBox(height: AppSpacing.sm),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.calendar_today_outlined, size: 18),
                      label: Text(
                        '${l10n.get('startDate')}: ${fmt.format(_startDate)}',
                        overflow: TextOverflow.ellipsis,
                      ),
                      onPressed: () => _pickDate(isStart: true),
                    ),
                  ),
                  const SizedBox(width: AppSpacing.xs),
                  Expanded(
                    child: OutlinedButton.icon(
                      icon: const Icon(Icons.event_outlined, size: 18),
                      label: Text(
                        _endDate != null
                            ? '${l10n.get('endDate')}: ${fmt.format(_endDate!)}'
                            : l10n.get('endDate'),
                        overflow: TextOverflow.ellipsis,
                      ),
                      onPressed: () => _pickDate(isStart: false),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.md),
              PharmaPrimaryButton(
                label: l10n.save,
                isLoading: _saving,
                onPressed: _save,
              ),
            ],
          ),
        ),
      )),
    );
  }
}
