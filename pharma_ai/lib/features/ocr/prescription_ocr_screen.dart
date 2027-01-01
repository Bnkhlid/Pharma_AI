import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/core.dart';
import '../../models/medication_model.dart';
import '../../models/patient_model.dart';
import '../../models/prescription_model.dart';
import '../../models/saved_ai_models.dart';
import '../../services/firestore_service.dart';
import '../../services/functions_service.dart';
import '../../services/storage_service.dart';
import '../../widgets/widgets.dart';
import '../ai_assistant/ai_assistant_screen.dart';
import '../auth/auth_provider.dart';
import '../history/saved_history_hub_screen.dart';
import '../interactions/interaction_checker_screen.dart';

/// Prescription scan screen using the two-stage pipeline:
/// Stage 1: Vision transcription (`Auto: Gemini -> Cloudflare Vision -> Groq Vision`)
/// Stage 2: Text-only structuring (`Gemini -> Cloudflare -> Groq`)
///
/// UI shows ONE clean result box (no duplicate text fields below), per-line BiDi
/// alignment for mixed Arabic/English text, clean medicine rows with explicit Add
/// confirmation for patients, optional Edit dialog, and Save/Copy/Share/Expand.
class PrescriptionOcrScreen extends StatefulWidget {
  const PrescriptionOcrScreen({
    super.key,
    this.patientId,
    this.initialSaved,
  });

  final String? patientId;
  final SavedPrescription? initialSaved;

  @override
  State<PrescriptionOcrScreen> createState() => _PrescriptionOcrScreenState();
}

class _PrescriptionOcrScreenState extends State<PrescriptionOcrScreen> {
  final _picker = ImagePicker();

  Uint8List? _localPreviewBytes;
  String? _localImageName;
  String _localMimeType = 'image/jpeg';
  int? _originalSizeKb;
  int? _compressedSizeKb;

  String _rawText = '';
  List<String> _parsedMedicines = [];
  String _notes = '';

  String _preferredVisionProvider = 'auto';
  bool _hasScanResult = false;
  bool _isDraftResult = true;
  bool _analyzing = false;
  bool _cancelled = false;
  bool _saving = false;
  bool _sendingToPharmacist = false;
  bool _savedToHistory = false;
  String? _providerBadge;
  String? _structuringBadge;
  String? _error;
  String? _sessionSavedId;

  @override
  void initState() {
    super.initState();
    final saved = widget.initialSaved;
    if (saved != null) {
      _localImageName = saved.localImageName;
      _rawText = saved.rawText;
      _parsedMedicines = List<String>.from(saved.items);
      _notes = saved.notes;
      _hasScanResult = true;
      _isDraftResult = saved.isDraft;
      _savedToHistory = true;
    }
  }

  String _detectMimeType(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    return 'image/jpeg';
  }

  String _friendlyProvider(String? provider, [String? model]) {
    final m = (model ?? '').toLowerCase();
    switch (provider?.toLowerCase()) {
      case 'gemini':
        if (m.contains('3-flash')) return 'Gemini • 3 Flash';
        if (m.contains('2.5-flash')) return 'Gemini • 2.5 Flash';
        return 'Gemini';
      case 'cloudflare':
        if (m.contains('mistral-small-3.1')) return 'Workers AI • Mistral 3.1';
        if (m.contains('llama-4-scout')) return 'Workers AI • Llama 4 Scout';
        if (m.contains('moondream')) return 'Workers AI • Moondream 3.1';
        if (m.contains('llama-3.2')) return 'Workers AI • Llama 3.2';
        return 'Workers AI';
      case 'groq':
        if (m.contains('qwen3.8')) return 'Groq • Qwen 3.8';
        return 'Groq';
      default:
        return '';
    }
  }

  String _selectedProviderLabel(bool isAr) {
    for (final opt in _visionProviderOptions(isAr)) {
      if (opt.$1 == _preferredVisionProvider) return opt.$2;
    }
    return isAr ? 'تلقائي (الأفضل والأسرع)' : 'Auto (Best Available)';
  }

  List<(String, String, String, String)> _visionProviderOptions(bool isAr) {
    return <(String, String, String, String)>[
      (
        'auto',
        isAr ? 'تلقائي (الأفضل والأسرع)' : 'Auto (Best Available)',
        isAr
            ? 'Gemini ← Cloudflare ← Groq (احتياطي تلقائي)'
            : 'Gemini → Cloudflare → Groq (auto failover)',
        '',
      ),
      (
        'gemini:gemini-3-flash-preview',
        'Gemini 3 Flash Preview',
        isAr ? 'الافتراضي • سريع ودقيق للصور' : 'Default • Fast & accurate',
        'Google Gemini',
      ),
      (
        'gemini:gemini-2.5-flash',
        'Gemini 2.5 Flash',
        isAr ? 'بديل من جوجل (يُحوَّل تلقائيًا عند الحاجة)' : 'Google fallback model',
        'Google Gemini',
      ),
      (
        'cloudflare:@cf/mistralai/mistral-small-3.1-24b-instruct',
        'Mistral Small 3.1 24B',
        isAr
            ? 'قوي بالعربي والإنجليزي • بدون احتفاظ بالبيانات'
            : 'Strong AR/EN • Zero Data Retention',
        'Cloudflare Workers AI',
      ),
      (
        'cloudflare:@cf/meta/llama-4-scout-17b-16e-instruct',
        'Llama 4 Scout 17B',
        isAr ? 'موديل متعدد الوسائط من Meta' : 'Meta multimodal vision model',
        'Cloudflare Workers AI',
      ),
      (
        'cloudflare:@cf/meta/llama-3.2-11b-vision-instruct',
        'Llama 3.2 11B Vision',
        isAr ? 'الموديل الأساسي المفعّل على Cloudflare' : 'Current default Cloudflare model',
        'Cloudflare Workers AI',
      ),
      (
        'cloudflare:@cf/moondream/moondream3.1-9B-A2B',
        'Moondream 3.1 9B',
        isAr ? 'سريع وخفيف لقراءة النصوص' : 'Fast & lightweight text reader',
        'Cloudflare Workers AI',
      ),
      (
        'groq:qwen/qwen3.8-27b',
        'Qwen 3.8 27B (Vision)',
        isAr
            ? 'يدعم الصور على Groq • فعّل Zero Retention من لوحة Groq'
            : 'Groq multimodal • Enable Zero Retention in Groq Console',
        'Groq',
      ),
    ];
  }

  Future<({Uint8List bytes, String mime})> _prepareUploadBytes(
    Uint8List raw,
    String mime,
  ) async {
    // image_picker already downscales & JPEG-compresses to 1024x1280 @ 75%.
    // Avoid decoding large images to uncompressed PNG in Dart (prevents OOM crashes).
    if (raw.lengthInBytes <= 2 * 1024 * 1024) {
      return (bytes: raw, mime: mime);
    }
    try {
      final codec = await ui.instantiateImageCodec(raw, targetWidth: 960);
      final frame = await codec.getNextFrame();
      final pngData =
          await frame.image.toByteData(format: ui.ImageByteFormat.png);
      frame.image.dispose();
      codec.dispose();
      if (pngData != null) {
        final scaled = pngData.buffer.asUint8List();
        if (scaled.lengthInBytes < raw.lengthInBytes) {
          return (bytes: scaled, mime: 'image/png');
        }
      }
    } catch (e) {
      debugPrint('[Scan] Client image downscale skipped: $e');
    }
    return (bytes: raw, mime: mime);
  }

  Future<void> _showVisionProviderPicker() async {
    final l10n = AppLocalizations.of(context);
    final isAr = l10n.isArabic;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final options = _visionProviderOptions(isAr);
    final accent = isDark ? AppColors.darkAccent : AppColors.primary;

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: isDark ? AppColors.darkSurface : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(AppSpacing.radiusCard),
        ),
      ),
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(ctx).height * 0.82,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpacing.lg),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  isAr ? 'مزوّد وموديل قراءة الصورة' : 'Scan Provider & Model',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: AppSpacing.xs),
                Text(
                  isAr
                      ? 'اختر تلقائي للتبديل السريع بين المزوّدين أو حدد موديل معيّن.'
                      : 'Choose Auto for failover or pick a specific vision model.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: AppSpacing.sm),
                ...() {
                  final widgets = <Widget>[];
                  String lastGroup = '';
                  for (final opt in options) {
                    if (opt.$4.isNotEmpty && opt.$4 != lastGroup) {
                      lastGroup = opt.$4;
                      widgets.add(
                        Padding(
                          padding: const EdgeInsets.only(
                            top: AppSpacing.sm,
                            bottom: AppSpacing.xxs,
                          ),
                          child: Text(
                            lastGroup,
                            style: Theme.of(context)
                                .textTheme
                                .labelMedium
                                ?.copyWith(
                                  color: accent,
                                  fontWeight: FontWeight.w700,
                                ),
                          ),
                        ),
                      );
                    }
                    final selected = _preferredVisionProvider == opt.$1;
                    widgets.add(
                      ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: AppSpacing.xs,
                          vertical: 2,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                        tileColor: selected
                            ? accent.withValues(alpha: 0.10)
                            : Colors.transparent,
                        leading: Icon(
                          selected
                              ? Icons.radio_button_checked_rounded
                              : Icons.radio_button_off_rounded,
                          color: selected
                              ? accent
                              : Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                        title: Text(
                          opt.$2,
                          style: Theme.of(context)
                              .textTheme
                              .bodyMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          opt.$3,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        onTap: () {
                          setState(() => _preferredVisionProvider = opt.$1);
                          Navigator.pop(ctx);
                        },
                      ),
                    );
                  }
                  return widgets;
                }(),
                const SizedBox(height: AppSpacing.sm),
                const Divider(height: 1),
                const SizedBox(height: AppSpacing.sm),
                Text(
                  isAr
                      ? 'ملاحظة: يتم استخدام Groq (gpt-oss-120b) تلقائيًا في المرحلة الثانية لترتيب النص فقط. OpenCode غير متاح حاليًا من الخادم.'
                      : 'Note: Groq (gpt-oss-120b) is used automatically for text-only structuring. OpenCode is currently unavailable from external servers.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _pickImage(ImageSource source) async {
    final l10n = AppLocalizations.of(context);
    try {
      final file = await _picker.pickImage(
        source: source,
        maxWidth: 1024,
        maxHeight: 1280,
        imageQuality: 75,
      );
      if (file == null) return;
      final rawBytes = await file.readAsBytes();
      final origKb = (rawBytes.lengthInBytes / 1024).ceil();
      final prepared = await _prepareUploadBytes(
        rawBytes,
        _detectMimeType(file.name),
      );
      final compKb = (prepared.bytes.lengthInBytes / 1024).ceil();
      debugPrint(
        '[Scan] Image pipeline: orig=${rawBytes.lengthInBytes}B (${origKb}KB) sent=${prepared.bytes.lengthInBytes}B (${compKb}KB) maxDim=1024x1280 jpegQuality=75 mime=${prepared.mime}',
      );
      if (!mounted) return;
      setState(() {
        _localPreviewBytes = prepared.bytes;
        _localImageName = file.name;
        _localMimeType = prepared.mime;
        _originalSizeKb = origKb;
        _compressedSizeKb = compKb;
        _rawText = '';
        _parsedMedicines = [];
        _notes = '';
        _hasScanResult = false;
        _isDraftResult = true;
        _savedToHistory = false;
        _providerBadge = null;
        _structuringBadge = null;
        _error = null;
        _sessionSavedId = null;
      });
    } catch (_) {
      if (mounted) setState(() => _error = l10n.errorGeneric);
    }
  }

  Future<void> _analyzePrescription() async {
    final bytes = _localPreviewBytes;
    if (bytes == null || _analyzing) return;

    final l10n = AppLocalizations.of(context);
    final functions = context.read<FunctionsService>();

    setState(() {
      _analyzing = true;
      _cancelled = false;
      _error = null;
      _savedToHistory = false;
    });

    try {
      final result = await functions.analyzePrescriptionOcr(
        imageBytes: bytes,
        mimeType: _localMimeType,
        languageCode: l10n.locale.languageCode,
        preferredProvider: _preferredVisionProvider,
        allowFallback: true,
      );
      if (!mounted || _cancelled) return;

      final medsRaw = (result['medicines'] as List<dynamic>?) ?? const [];
      final itemsRaw = (result['items'] as List<dynamic>?) ?? const [];
      final formattedMeds = <String>[];
      if (medsRaw.isNotEmpty) {
        for (final m in medsRaw) {
          final s = m.toString().trim();
          if (s.isNotEmpty) formattedMeds.add(s);
        }
      } else if (itemsRaw.isNotEmpty) {
        for (final item in itemsRaw) {
          if (item is Map) {
            final line = [
              item['name'],
              item['dosage'],
              item['frequency'],
            ]
                .map((e) => (e ?? '').toString().trim())
                .where((e) => e.isNotEmpty)
                .join(' • ');
            if (line.isNotEmpty) formattedMeds.add(line);
          }
        }
      }

      final rawText = (result['rawText'] as String?)?.trim() ?? '';
      final notes = (result['notes'] as String?)?.trim() ?? '';

      setState(() {
        _hasScanResult = true;
        _rawText = rawText;
        _parsedMedicines = formattedMeds;
        _notes = notes;
        _isDraftResult = true;
        _providerBadge = _friendlyProvider(
          result['provider'] as String?,
          result['model'] as String?,
        );
        final s2 = _friendlyProvider(
          result['structuringProvider'] as String?,
          result['structuringModel'] as String?,
        );
        _structuringBadge = s2.isNotEmpty ? s2 : null;
      });
    } catch (e) {
      if (!mounted || _cancelled) return;
      setState(() => _error = localizedAiError(e, l10n));
    } finally {
      if (mounted) setState(() => _analyzing = false);
    }
  }

  void _cancelAnalysis() {
    setState(() {
      _cancelled = true;
      _analyzing = false;
    });
  }

  Future<void> _openEditDialog() async {
    final l10n = AppLocalizations.of(context);
    final rawCtrl = TextEditingController(text: _rawText);
    final medsCtrl = TextEditingController(text: _parsedMedicines.join('\n'));
    final notesCtrl = TextEditingController(text: _notes);

    final saved = await AppDialog.show<bool>(
      context,
      builder: (ctx) => AppDialog(
        type: AppAlertType.info,
        icon: Icons.edit_outlined,
        title: l10n.isArabic ? 'تعديل القراءة' : 'Edit Scan Result',
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: rawCtrl,
              maxLines: 3,
              decoration: InputDecoration(labelText: l10n.get('extractedText')),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: medsCtrl,
              maxLines: 3,
              decoration: InputDecoration(
                labelText: l10n.get('parsedMedicines'),
              ),
            ),
            const SizedBox(height: AppSpacing.sm),
            TextField(
              controller: notesCtrl,
              maxLines: 2,
              decoration: InputDecoration(labelText: l10n.get('clinicalNotes')),
            ),
          ],
        ),
        primaryLabel: l10n.save,
        onPrimary: () => Navigator.pop(ctx, true),
        secondaryLabel: l10n.cancel,
        onSecondary: () => Navigator.pop(ctx, false),
      ),
    );
    if (saved == true && mounted) {
      setState(() {
        _rawText = rawCtrl.text.trim();
        _parsedMedicines = medsCtrl.text
            .split(RegExp(r'[\n,]'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        _notes = notesCtrl.text.trim();
        _savedToHistory = false;
      });
    }
    rawCtrl.dispose();
    medsCtrl.dispose();
    notesCtrl.dispose();
  }

  Future<void> _confirmAndAddToMyMedications(String rawMedLine) async {
    final user = context.read<AppAuthProvider>().appUser;
    if (user == null || user.isPharmacist) return;
    final l10n = AppLocalizations.of(context);
    final isAr = l10n.isArabic;

    final parts = rawMedLine.split('•').map((e) => e.trim()).toList();
    final medName = parts.isNotEmpty ? parts.first : rawMedLine.trim();
    final medStrength = parts.length > 1 ? parts[1] : '';
    final medFreq = parts.length > 2 ? parts[2] : '';

    final confirmed = await AppDialog.confirm(
      context,
      type: AppAlertType.warning,
      icon: Icons.medication_outlined,
      title: isAr ? 'تأكيد إضافة دواء' : 'Confirm Add Medicine',
      message: isAr
          ? 'هذه قراءة غير مؤكدة بالذكاء الاصطناعي. هل تريد إضافة الدواء التالي إلى قائمة أدويتك؟\n\n$medName${medStrength.isNotEmpty ? '\nالتركيز / الشكل: $medStrength' : ''}${medFreq.isNotEmpty ? '\nالتكرار المقروء: $medFreq' : ''}\n\nلن يتم إنشاء تنبيهات أو خطة علاج تلقائيًا.'
          : 'This is an unverified AI reading. Add this medicine to My Medications?\n\n$medName${medStrength.isNotEmpty ? '\nStrength / Form: $medStrength' : ''}${medFreq.isNotEmpty ? '\nFrequency read: $medFreq' : ''}\n\nNo reminders or treatment plan will be created automatically.',
      confirmLabel: isAr ? 'إضافة لأدويتي' : 'Add to My Medications',
      cancelLabel: l10n.cancel,
    );
    if (!confirmed || !mounted) return;

    final firestore = context.read<FirestoreService>();
    try {
      await firestore.savePatientMedication(
        PatientMedication(
          id: '',
          patientId: user.uid,
          medicineName: medName,
          dosage: medStrength,
          frequency: medFreq.isNotEmpty
              ? medFreq
              : (isAr ? 'راجع الصيدلي' : 'Confirm with pharmacist'),
          instructions: isAr
              ? 'مضاف من مسح غير مؤكد — يرجى التأكد من العبوة أو الصيدلي.'
              : 'Added from unverified scan — confirm against box or pharmacist.',
        ),
      );
      if (!mounted) return;
      AppSnackBar.show(
        context,
        type: AppAlertType.success,
        message: isAr
            ? 'تمت إضافة "$medName" إلى أدويتي.'
            : '"$medName" added to My Medications.',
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

  Future<void> _sendToLinkedPharmacist(String pharmacistId) async {
    final user = context.read<AppAuthProvider>().appUser;
    if (user == null || pharmacistId.isEmpty || _sendingToPharmacist) return;
    final l10n = AppLocalizations.of(context);
    final isAr = l10n.isArabic;

    setState(() => _sendingToPharmacist = true);
    try {
      await context.read<FirestoreService>().savePrescription(
            Prescription(
              id: '',
              patientId: user.uid,
              pharmacistId: pharmacistId,
              localImageName: _localImageName,
              ocrRawText: _rawText,
              parsedMedicines: _parsedMedicines,
              verifiedByPharmacist: false,
              status: PrescriptionStatus.pendingVerification,
              notes: _notes,
              createdAt: DateTime.now(),
            ),
          );
      if (!mounted) return;
      AppSnackBar.show(
        context,
        type: AppAlertType.success,
        message: isAr
            ? 'تم إرسال القراءة (النص فقط) إلى الصيدلي المرتبط للمراجعة.'
            : 'Scan metadata sent to your linked pharmacist for review.',
      );
    } catch (e) {
      if (!mounted) return;
      AppSnackBar.show(
        context,
        type: AppAlertType.error,
        message: localizedFirestoreError(e, l10n),
      );
    } finally {
      if (mounted) setState(() => _sendingToPharmacist = false);
    }
  }

  Future<void> _savePrescriptionMetadata() async {
    final user = context.read<AppAuthProvider>().appUser;
    if (user == null) return;

    final l10n = AppLocalizations.of(context);
    final isAr = l10n.isArabic;

    setState(() {
      _saving = true;
    });

    try {
      final firestore = context.read<FirestoreService>();
      _sessionSavedId ??= widget.initialSaved?.id.isNotEmpty == true
          ? widget.initialSaved!.id
          : 'rx_${user.uid}_${DateTime.now().microsecondsSinceEpoch}';
      // Always save to owner's own Saved History for easy review (metadata only; image stays local).
      await firestore
          .saveSavedPrescription(
            user.uid,
            SavedPrescription(
              id: _sessionSavedId!,
              localImageName: _localImageName ?? '',
              rawText: _rawText,
              items: _parsedMedicines,
              notes: _notes,
              isDraft: false,
              verifiedByPharmacist: false,
              verifiedByName: '',
              createdAt: DateTime.now(),
            ),
          )
          .timeout(const Duration(seconds: 12));
      if (!mounted) return;
      setState(() {
        _savedToHistory = true;
        _isDraftResult = false;
      });
      AppSnackBar.show(
        context,
        type: AppAlertType.success,
        message: isAr
            ? 'تم حفظ قراءة الروشتة في السجل بنجاح.'
            : 'Prescription reading saved to History.',
      );
    } catch (e) {
      debugPrint('[Scan] saveSavedPrescription error: $e');
      if (mounted) {
        showFirestoreErrorToast(context, e, l10n);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  String _plainExportText(AppLocalizations l10n) {
    final isAr = l10n.isArabic;
    final parts = <String>[
      l10n.get('scanPrescription'),
      if (_rawText.isNotEmpty) '${l10n.get('extractedText')}:\n$_rawText',
      if (_parsedMedicines.isNotEmpty)
        '${l10n.get('parsedMedicines')}:\n${_parsedMedicines.map((m) => '• $m').join('\n')}',
      '${l10n.get('clinicalNotes')}:\n${_notes.isNotEmpty ? _notes : (isAr ? 'لا توجد ملاحظات مستخرجة.' : 'No notes extracted.')}',
    ];
    return parts.join('\n\n');
  }

  String _extractMedicineQuery(String medLine) {
    final firstPart = medLine.split('•').first.trim();
    return firstPart.isNotEmpty ? firstPart : medLine.trim();
  }

  void _openMedicineDetails(String medLine) {
    final l10n = AppLocalizations.of(context);
    final query = _extractMedicineQuery(medLine);
    final prompt = l10n.isArabic
        ? 'اشرح لي دواء $medLine بالتفصيل: ما هي استخداماته، الأعراض الجانبية الشائعة، التحذيرات المهمة، وطريقة الحفظ؟'
        : 'Explain $medLine in detail: uses, common side effects, key warnings, and storage instructions.';
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AiAssistantScreen(initialPrompt: prompt),
      ),
    );
    // Keep import used cleanly if needed in future catalog shortcut.
    assert(query.isNotEmpty || true);
  }

  void _openInteractionChecker() {
    final names = _parsedMedicines
        .map(_extractMedicineQuery)
        .where((e) => e.isNotEmpty)
        .toList();
    if (names.length < 2) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => InteractionCheckerScreen(initialMedicines: names),
      ),
    );
  }

  void _openExpandedView(AppLocalizations l10n) {
    final isAr = l10n.isArabic;
    final exportText = _plainExportText(l10n);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (ctx) => Scaffold(
          appBar: AppBar(
            title: Text(l10n.get('scanPrescription')),
            actions: [
              IconButton(
                tooltip: isAr ? 'نسخ' : 'Copy',
                icon: const Icon(Icons.copy_rounded),
                onPressed: () => PharmaResultBox.copyText(ctx, exportText),
              ),
              IconButton(
                tooltip: isAr ? 'مشاركة' : 'Share',
                icon: const Icon(Icons.share_outlined),
                onPressed: () =>
                    PharmaResultBox.sharePlainText(ctx, exportText),
              ),
            ],
          ),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(AppSpacing.md),
              child: _SingleScanResultCard(
                rawText: _rawText,
                parsedMedicines: _parsedMedicines,
                notes: _notes,
                isPharmacist:
                    context.read<AppAuthProvider>().appUser?.isPharmacist ??
                        false,
                isDraft: _isDraftResult,
                providerBadge: _providerBadge,
                structuringBadge: _structuringBadge,
                isSaved: _savedToHistory,
                onSave: null,
                onCopy: () => PharmaResultBox.copyText(ctx, exportText),
                onShare: () => PharmaResultBox.sharePlainText(ctx, exportText),
                onEdit: null,
                onExpand: null,
                onAddMedicine: null,
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isAr = l10n.isArabic;
    final authUser = context.watch<AppAuthProvider>().appUser;
    final isPharmacist = authUser?.isPharmacist ?? false;
    final storageEnabled = context.watch<StorageService>().isEnabled;
    final firestore = context.read<FirestoreService>();
    final exportText = _plainExportText(l10n);

    final bannerMessage = isPharmacist
        ? l10n.ocrVerificationRequired
        : (isAr
            ? 'قراءة غير مؤكدة بالذكاء الاصطناعي — قد تحتوي على أخطاء وليست وصفة طبية مؤكدة أو نصيحة طبية.'
            : 'Unverified AI reading — may contain reading errors and is not a confirmed prescription or medical advice.');

    return Scaffold(
      appBar: PharmaGlassAppBar(
        centerTitle: false,
        title: Text(l10n.get('scanPrescription')),
        actions: [
          IconButton(
            tooltip: isAr ? 'مزوّد قراءة الصورة' : 'Scan Provider',
            icon: const Icon(Icons.tune_rounded),
            onPressed: _analyzing ? null : _showVisionProviderPicker,
          ),
          IconButton(
            tooltip: isAr ? 'المحفوظات والسجل' : 'Saved / History',
            icon: const Icon(Icons.history_rounded),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SavedHistoryHubScreen(initialTab: 2),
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
            AppSpacing.xl + MediaQuery.paddingOf(context).bottom,
          ),
          children: [
            PharmaSubtleAiNotice(message: bannerMessage),
            const SizedBox(height: AppSpacing.md),
            Container(
              height: 200,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surfaceContainerHighest,
                borderRadius: BorderRadius.circular(AppSpacing.radiusCardMin),
                border: Border.all(
                  color: Theme.of(context).colorScheme.outline,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: _localPreviewBytes != null
                  ? Image.memory(
                      _localPreviewBytes!,
                      fit: BoxFit.contain,
                      width: double.infinity,
                    )
                  : Center(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpacing.md),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.receipt_long_outlined,
                              size: 44,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                            const SizedBox(height: AppSpacing.xs),
                            Text(
                              storageEnabled
                                  ? l10n.get('pickImagePrompt')
                                  : l10n.get('localPreviewOnly'),
                              style: Theme.of(context).textTheme.bodyMedium,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    ),
            ),
            if (_originalSizeKb != null && _compressedSizeKb != null) ...[
              const SizedBox(height: AppSpacing.xs),
              Text(
                _originalSizeKb == _compressedSizeKb
                    ? '${l10n.get('ocrCompressedLabel')}: \u2066$_compressedSizeKb KB\u2069'
                    : '${l10n.get('ocrCompressedLabel')}: \u2066$_originalSizeKb KB → $_compressedSizeKb KB\u2069',
                style: Theme.of(context).textTheme.bodySmall,
                textAlign: TextAlign.center,
              ),
            ],
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: PharmaSecondaryButton(
                    label: l10n.get('gallery'),
                    icon: Icons.photo_library_outlined,
                    onPressed: _analyzing
                        ? null
                        : () => _pickImage(ImageSource.gallery),
                  ),
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: PharmaSecondaryButton(
                    label: l10n.get('camera'),
                    icon: Icons.camera_alt_outlined,
                    onPressed: _analyzing
                        ? null
                        : () => _pickImage(ImageSource.camera),
                  ),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.sm),
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: InkWell(
                borderRadius: BorderRadius.circular(999),
                onTap: _analyzing ? null : _showVisionProviderPicker,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: (Theme.of(context).brightness == Brightness.dark
                            ? AppColors.darkAccent
                            : AppColors.primary)
                        .withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(
                      color: (Theme.of(context).brightness == Brightness.dark
                              ? AppColors.darkAccent
                              : AppColors.primary)
                          .withValues(alpha: 0.28),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        size: 16,
                        color: Theme.of(context).brightness == Brightness.dark
                            ? AppColors.darkAccent
                            : AppColors.primary,
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          _selectedProviderLabel(isAr),
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context)
                              .textTheme
                              .labelMedium
                              ?.copyWith(fontWeight: FontWeight.w600),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (_localPreviewBytes != null) ...[
              const SizedBox(height: AppSpacing.sm),
              if (_analyzing)
                _StagedScanProgress(
                  isArabic: l10n.isArabic,
                  cancelLabel: l10n.cancel,
                  onCancel: _cancelAnalysis,
                )
              else
                PharmaPrimaryButton(
                  label: l10n.get('scanPrescription'),
                  icon: Icons.document_scanner_outlined,
                  onPressed: _analyzePrescription,
                ),
            ],
            if (_error != null) ...[
              const SizedBox(height: AppSpacing.md),
              PharmaErrorView(message: _error, onRetry: _analyzePrescription),
            ],
            if (_hasScanResult) ...[
              const SizedBox(height: AppSpacing.lg),
              _SingleScanResultCard(
                rawText: _rawText,
                parsedMedicines: _parsedMedicines,
                notes: _notes,
                isPharmacist: isPharmacist,
                isDraft: _isDraftResult,
                providerBadge: _providerBadge,
                structuringBadge: _structuringBadge,
                isSaved: _savedToHistory,
                onSave: _savePrescriptionMetadata,
                onCopy: () => PharmaResultBox.copyText(context, exportText),
                onShare: () =>
                    PharmaResultBox.sharePlainText(context, exportText),
                onEdit: _openEditDialog,
                onExpand: () => _openExpandedView(l10n),
                onAddMedicine: isPharmacist
                    ? null
                    : (med) => _confirmAndAddToMyMedications(med),
                onLookupMedicine: _openMedicineDetails,
                onCheckInteractions: _parsedMedicines.length >= 2
                    ? _openInteractionChecker
                    : null,
              ),
              const SizedBox(height: AppSpacing.sm),
              PharmaPrimaryButton(
                label: l10n.isArabic ? 'حفظ في السجل' : 'Save to History',
                icon: Icons.bookmark_border_rounded,
                isLoading: _saving,
                onPressed: (_rawText.isNotEmpty || _parsedMedicines.isNotEmpty)
                    ? _savePrescriptionMetadata
                    : null,
              ),
              if (!isPharmacist && authUser != null)
                StreamBuilder<PatientProfile?>(
                  stream: firestore.watchMyPatientProfile(authUser.uid),
                  builder: (context, snap) {
                    final linkedPharmacistId =
                        snap.data?.assignedPharmacistId ?? '';
                    if (linkedPharmacistId.isEmpty) {
                      return const SizedBox.shrink();
                    }
                    return Padding(
                      padding: const EdgeInsets.only(top: AppSpacing.sm),
                      child: PharmaSecondaryButton(
                        label: isAr
                            ? 'إرسال إلى الصيدلي المرتبط'
                            : 'Send to my pharmacist',
                        icon: Icons.send_outlined,
                        onPressed: _sendingToPharmacist
                            ? null
                            : () => _sendToLinkedPharmacist(linkedPharmacistId),
                      ),
                    );
                  },
                ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Single clean result box with per-line Arabic/English BiDi alignment,
/// clean parsed medicine rows, notes, status/provider badges, and actions.
class _SingleScanResultCard extends StatelessWidget {
  const _SingleScanResultCard({
    required this.rawText,
    required this.parsedMedicines,
    required this.notes,
    required this.isPharmacist,
    required this.isDraft,
    required this.providerBadge,
    required this.structuringBadge,
    required this.isSaved,
    required this.onSave,
    required this.onCopy,
    required this.onShare,
    required this.onEdit,
    required this.onExpand,
    required this.onAddMedicine,
    this.onLookupMedicine,
    this.onCheckInteractions,
  });

  final String rawText;
  final List<String> parsedMedicines;
  final String notes;
  final bool isPharmacist;
  final bool isDraft;
  final String? providerBadge;
  final String? structuringBadge;
  final bool isSaved;
  final VoidCallback? onSave;
  final VoidCallback onCopy;
  final VoidCallback onShare;
  final VoidCallback? onEdit;
  final VoidCallback? onExpand;
  final ValueChanged<String>? onAddMedicine;
  final ValueChanged<String>? onLookupMedicine;
  final VoidCallback? onCheckInteractions;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final isAr = l10n.isArabic;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? AppColors.darkAccent : AppColors.primary;

    final isVerified = isPharmacist && !isDraft;
    final badgeLabel = isPharmacist
        ? (!isDraft
            ? (isAr ? 'معتمد من الصيدلي' : 'Verified by Pharmacist')
            : (isAr
                ? 'قراءة بالذكاء الاصطناعي • للمراجعة'
                : 'AI Reading • For Review'))
        : (isAr
            ? 'قراءة بالذكاء الاصطناعي • غير مؤكدة'
            : 'AI Reading • Unverified');

    final badgeBg = isVerified
        ? AppColors.success.withValues(alpha: 0.14)
        : accent.withValues(alpha: 0.12);
    final badgeFg = isVerified ? AppColors.success : accent;

    return Container(
      decoration: BoxDecoration(
        color: isDark
            ? AppColors.darkSurfaceElevated
            : Colors.white.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(AppSpacing.radiusCardMin),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : AppColors.lightBorder,
          width: 1.2,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.05),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(AppSpacing.md + 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Status + Provider badges row
          Wrap(
            spacing: AppSpacing.xs,
            runSpacing: AppSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
                  border: Border.all(
                    color: badgeFg.withValues(alpha: 0.28),
                  ),
                ),
                child: Text(
                  badgeLabel,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: badgeFg,
                        fontWeight: FontWeight.w700,
                      ),
                ),
              ),
              if (providerBadge != null && providerBadge!.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(AppSpacing.radiusPill),
                  ),
                  child: Text(
                    structuringBadge != null &&
                            structuringBadge != providerBadge
                        ? '$providerBadge → $structuringBadge'
                        : providerBadge!,
                    textDirection: TextDirection.ltr,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: accent,
                        ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: AppSpacing.md),

          // Extracted Text (per-line BiDi)
          Text(
            l10n.get('extractedText'),
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: accent,
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: AppSpacing.xs),
          _BidiTextBlock(
            text: rawText.isNotEmpty
                ? rawText
                : (isAr
                    ? 'لم يتم استخراج نص واضح من الصورة.'
                    : 'No readable text extracted from the image.'),
          ),
          const SizedBox(height: AppSpacing.md),

          // Parsed Medicines
          Text(
            l10n.get('parsedMedicines'),
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: accent,
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: AppSpacing.xs),
          if (parsedMedicines.isEmpty)
            Text(
              isAr
                  ? 'لم يتم التعرف على أسماء أدوية تلقائيًا. راجع النص أعلاه أو أدخل الدواء يدويًا.'
                  : 'No medicines could be identified automatically. Review the text above or enter manually.',
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
            )
          else
            ...parsedMedicines.map(
              (medLine) => Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.sm,
                    vertical: AppSpacing.xs + 2,
                  ),
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.medication_outlined, size: 18, color: accent),
                      const SizedBox(width: AppSpacing.xs),
                      Expanded(child: _BidiTextBlock(text: medLine)),
                      if (onLookupMedicine != null)
                        IconButton(
                          tooltip: isAr ? 'اسأل AI عن الدواء' : 'Ask AI about medicine',
                          icon: Icon(
                            Icons.auto_awesome_rounded,
                            size: 19,
                            color: accent,
                          ),
                          onPressed: () => onLookupMedicine!(medLine),
                        ),
                      if (onAddMedicine != null)
                        TextButton(
                          onPressed: () => onAddMedicine!(medLine),
                          child: Text(isAr ? 'إضافة' : 'Add'),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          if (onCheckInteractions != null) ...[
            const SizedBox(height: AppSpacing.xs),
            OutlinedButton.icon(
              onPressed: onCheckInteractions,
              icon: const Icon(Icons.compare_arrows_rounded, size: 18),
              label: Text(
                isAr
                    ? 'فحص التفاعلات بين الأدوية المستخرجة'
                    : 'Check interactions between these medicines',
              ),
            ),
          ],
          const SizedBox(height: AppSpacing.md),

          // Clinical Notes
          Text(
            l10n.get('clinicalNotes'),
            style: Theme.of(context).textTheme.titleSmall?.copyWith(
                  color: accent,
                  fontWeight: FontWeight.w700,
                ),
          ),
          const SizedBox(height: AppSpacing.xs),
          _BidiTextBlock(
            text: notes.isNotEmpty
                ? notes
                : (isAr ? 'لا توجد ملاحظات مستخرجة.' : 'No notes extracted.'),
          ),

          const SizedBox(height: AppSpacing.sm),
          const Divider(height: 1),
          const SizedBox(height: 4),
          Wrap(
            spacing: 2,
            runSpacing: 2,
            children: [
              if (onSave != null)
                TextButton.icon(
                  icon: Icon(
                    isSaved
                        ? Icons.bookmark_rounded
                        : Icons.bookmark_border_rounded,
                    size: 17,
                    color: isSaved ? AppColors.success : accent,
                  ),
                  label: Text(
                    isSaved
                        ? (isAr ? 'محفوظ' : 'Saved')
                        : l10n.save,
                    style: TextStyle(
                      color: isSaved ? AppColors.success : accent,
                    ),
                  ),
                  onPressed: onSave,
                ),
              TextButton.icon(
                icon: Icon(Icons.copy_rounded, size: 17, color: accent),
                label: Text(isAr ? 'نسخ' : 'Copy'),
                onPressed: onCopy,
              ),
              TextButton.icon(
                icon: Icon(Icons.share_outlined, size: 17, color: accent),
                label: Text(isAr ? 'مشاركة' : 'Share'),
                onPressed: onShare,
              ),
              if (onEdit != null)
                TextButton.icon(
                  icon: Icon(Icons.edit_outlined, size: 17, color: accent),
                  label: Text(l10n.get('edit')),
                  onPressed: onEdit,
                ),
              if (onExpand != null)
                TextButton.icon(
                  icon: Icon(Icons.open_in_full_rounded, size: 17, color: accent),
                  label: Text(isAr ? 'توسيع' : 'Expand'),
                  onPressed: onExpand,
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Renders each line with its own natural text direction (RTL for Arabic lines,
/// LTR for English/Latin lines) so mixed prescription text aligns cleanly.
class _BidiTextBlock extends StatelessWidget {
  const _BidiTextBlock({required this.text});

  final String text;

  static final RegExp _arabicRe = RegExp(r'[\u0600-\u06FF]');

  @override
  Widget build(BuildContext context) {
    final lines = text.split('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: lines.map((line) {
        final isRtl = _arabicRe.hasMatch(line);
        return Directionality(
          textDirection: isRtl ? TextDirection.rtl : TextDirection.ltr,
          child: Text(
            line,
            textAlign: isRtl ? TextAlign.right : TextAlign.left,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(height: 1.5),
          ),
        );
      }).toList(),
    );
  }
}

/// Live staged progress card with elapsed seconds and cancel button.
class _StagedScanProgress extends StatefulWidget {
  const _StagedScanProgress({
    required this.isArabic,
    required this.cancelLabel,
    required this.onCancel,
  });

  final bool isArabic;
  final String cancelLabel;
  final VoidCallback onCancel;

  @override
  State<_StagedScanProgress> createState() => _StagedScanProgressState();
}

class _StagedScanProgressState extends State<_StagedScanProgress> {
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
    final stageLabel = _elapsedSec < 5
        ? (widget.isArabic ? 'جاري قراءة الصورة…' : 'Reading image…')
        : (widget.isArabic ? 'جاري استخراج الأدوية…' : 'Extracting medicines…');
    final elapsedText =
        widget.isArabic ? '$_elapsedSec ث' : '${_elapsedSec}s';
    return PharmaGlassSurface(
      borderRadius: AppSpacing.radiusCardMin,
      padding: const EdgeInsets.all(AppSpacing.md),
      child: Row(
        children: [
          const SizedBox(
            width: 20,
            height: 20,
            child: CircularProgressIndicator(strokeWidth: 2.2),
          ),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  stageLabel,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                ),
                Text(
                  elapsedText,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: widget.onCancel,
            child: Text(widget.cancelLabel),
          ),
        ],
      ),
    );
  }
}
