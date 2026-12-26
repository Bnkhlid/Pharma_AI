import 'medication_model.dart';
import 'medicine_model.dart';
import 'model_helpers.dart';

/// Privacy-safe structured medicine context attached to an AI Assistant
/// conversation (contains NO patient identity, email, phone, or adherence data).
class MedicineAiContext {
  const MedicineAiContext({
    required this.name,
    this.genericName = '',
    this.strength = '',
    this.dosageForm = '',
    this.category = '',
    this.requiresPrescription = false,
    this.isPsychiatry = false,
  });

  final String name;
  final String genericName;
  final String strength;
  final String dosageForm;
  final String category;
  final bool requiresPrescription;
  final bool isPsychiatry;

  factory MedicineAiContext.fromMedicine(Medicine m) {
    return MedicineAiContext(
      name: m.name,
      genericName: m.genericName,
      strength: m.strength,
      dosageForm: m.dosageForm,
      category: m.category,
      requiresPrescription: m.requiresPrescription,
      isPsychiatry: m.category.toLowerCase() == 'psychiatry',
    );
  }

  factory MedicineAiContext.fromPatientMedication(PatientMedication m) {
    return MedicineAiContext(
      name: m.medicineName,
      strength: m.dosage,
      dosageForm: m.route,
    );
  }

  factory MedicineAiContext.fromMap(Map<String, dynamic> map) {
    return MedicineAiContext(
      name: (map['name'] as String?) ?? '',
      genericName: (map['genericName'] as String?) ?? '',
      strength: (map['strength'] as String?) ?? '',
      dosageForm: (map['dosageForm'] as String?) ?? '',
      category: (map['category'] as String?) ?? '',
      requiresPrescription: (map['requiresPrescription'] as bool?) ?? false,
      isPsychiatry: (map['isPsychiatry'] as bool?) ?? false,
    );
  }

  Map<String, dynamic> toMap() => {
        'name': name,
        if (genericName.isNotEmpty) 'genericName': genericName,
        if (strength.isNotEmpty) 'strength': strength,
        if (dosageForm.isNotEmpty) 'dosageForm': dosageForm,
        if (category.isNotEmpty) 'category': category,
        'requiresPrescription': requiresPrescription,
        'isPsychiatry': isPsychiatry,
      };

  String toPromptPrefix() {
    final parts = <String>[
      'Medicine: $name',
      if (genericName.isNotEmpty) 'Generic: $genericName',
      if (strength.isNotEmpty) 'Strength: $strength',
      if (dosageForm.isNotEmpty) 'Form: $dosageForm',
      if (category.isNotEmpty) 'Category: $category',
      if (requiresPrescription || isPsychiatry) 'Rx: Prescription required',
      if (isPsychiatry) 'Psychiatric medication supervision applies',
    ];
    return '[Medicine Context: ${parts.join(' | ')}]';
  }
}

/// Metadata for a saved multi-turn AI Assistant conversation stored under
/// `users/{uid}/aiConversations/{conversationId}`.
class AiConversation {
  const AiConversation({
    required this.id,
    required this.title,
    required this.createdAt,
    required this.updatedAt,
    this.messageCount = 0,
    this.lastMessagePreview = '',
    this.medicineContext,
  });

  final String id;
  final String title;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int messageCount;
  final String lastMessagePreview;
  final MedicineAiContext? medicineContext;

  static String autoTitleFromText(String text, {bool isArabic = false}) {
    final cleaned = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (cleaned.isEmpty) {
      return isArabic ? 'محادثة جديدة' : 'New Conversation';
    }
    return cleaned.length <= 48 ? cleaned : '${cleaned.substring(0, 48)}…';
  }

  factory AiConversation.fromMap(Map<String, dynamic> map, String id) {
    final now = DateTime.now();
    final ctxRaw = map['medicineContext'];
    return AiConversation(
      id: id,
      title: (map['title'] as String?)?.trim().isNotEmpty == true
          ? (map['title'] as String).trim()
          : 'Conversation',
      createdAt: parseDateTime(map['createdAt']) ?? now,
      updatedAt: parseDateTime(map['updatedAt']) ?? now,
      messageCount: (map['messageCount'] as num?)?.toInt() ?? 0,
      lastMessagePreview: (map['lastMessagePreview'] as String?) ?? '',
      medicineContext: ctxRaw is Map
          ? MedicineAiContext.fromMap(Map<String, dynamic>.from(ctxRaw))
          : null,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'title': title,
      'createdAt': toTimestamp(createdAt),
      'updatedAt': toTimestamp(updatedAt),
      'messageCount': messageCount,
      'lastMessagePreview': lastMessagePreview,
      if (medicineContext != null)
        'medicineContext': medicineContext!.toMap(),
    };
  }
}
