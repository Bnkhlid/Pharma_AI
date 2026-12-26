import 'interaction_model.dart';
import 'model_helpers.dart';

/// Saved drug-interaction check stored owner-only under
/// `users/{uid}/savedInteractions/{id}`.
class SavedInteraction {
  const SavedInteraction({
    required this.id,
    required this.medicines,
    required this.severity,
    required this.description,
    this.sideEffectsMedA = const [],
    this.sideEffectsMedB = const [],
    this.combinedSideEffects = const [],
    this.warnings = const [],
    this.recommendation = '',
    this.whenToSeekHelp = '',
    this.disclaimer = '',
    this.provider = '',
    this.model = '',
    required this.createdAt,
  });

  final String id;
  final List<String> medicines;
  final InteractionSeverity severity;
  final String description;
  final List<String> sideEffectsMedA;
  final List<String> sideEffectsMedB;
  final List<String> combinedSideEffects;
  final List<String> warnings;
  final String recommendation;
  final String whenToSeekHelp;
  final String disclaimer;
  final String provider;
  final String model;
  final DateTime createdAt;

  String get title => medicines.join(' + ');

  factory SavedInteraction.fromResult(
    DrugInteractionResult r, {
    String id = '',
    DateTime? createdAt,
  }) {
    return SavedInteraction(
      id: id,
      medicines: r.medicines,
      severity: r.severity,
      description: r.summary,
      sideEffectsMedA: r.sideEffectsMedA,
      sideEffectsMedB: r.sideEffectsMedB,
      combinedSideEffects: r.combinedSideEffects,
      warnings: r.warnings,
      recommendation: r.clinicalGuidance,
      whenToSeekHelp: r.whenToSeekHelp,
      disclaimer: r.disclaimer,
      provider: r.provider,
      model: r.model,
      createdAt: createdAt ?? DateTime.now(),
    );
  }

  factory SavedInteraction.fromMap(Map<String, dynamic> map, String id) {
    return SavedInteraction(
      id: id,
      medicines: parseStringList(map['medicines']),
      severity: InteractionSeverity.fromString(map['severity'] as String?),
      description: (map['description'] as String?) ?? '',
      sideEffectsMedA: parseStringList(map['sideEffectsMedA']),
      sideEffectsMedB: parseStringList(map['sideEffectsMedB']),
      combinedSideEffects: parseStringList(map['combinedSideEffects']),
      warnings: parseStringList(map['warnings']),
      recommendation: (map['recommendation'] as String?) ?? '',
      whenToSeekHelp: (map['whenToSeekHelp'] as String?) ?? '',
      disclaimer: (map['disclaimer'] as String?) ?? '',
      provider: (map['provider'] as String?) ?? '',
      model: (map['model'] as String?) ?? '',
      createdAt: parseDateTime(map['createdAt']) ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'medicines': medicines,
      'severity': severity.name,
      'description': description,
      'sideEffectsMedA': sideEffectsMedA,
      'sideEffectsMedB': sideEffectsMedB,
      'combinedSideEffects': combinedSideEffects,
      'warnings': warnings,
      'recommendation': recommendation,
      'whenToSeekHelp': whenToSeekHelp,
      'disclaimer': disclaimer,
      'provider': provider,
      'model': model,
      'createdAt': toTimestamp(createdAt),
    };
  }

  DrugInteractionResult toResult() {
    return DrugInteractionResult(
      id: id,
      medicines: medicines,
      severity: severity,
      summary: description,
      sideEffectsMedA: sideEffectsMedA,
      sideEffectsMedB: sideEffectsMedB,
      combinedSideEffects: combinedSideEffects,
      warnings: warnings,
      clinicalGuidance: recommendation,
      whenToSeekHelp: whenToSeekHelp,
      disclaimer: disclaimer,
      provider: provider,
      model: model,
    );
  }
}

/// Saved OCR prescription extraction metadata stored owner-only under
/// `users/{uid}/savedPrescriptions/{id}`.
/// Strictly metadata only — images remain local-only and are never stored.
class SavedPrescription {
  const SavedPrescription({
    required this.id,
    this.localImageName = '',
    this.rawText = '',
    this.items = const [],
    this.notes = '',
    this.isDraft = true,
    this.verifiedByPharmacist = false,
    this.verifiedByName = '',
    required this.createdAt,
  });

  final String id;
  final String localImageName;
  final String rawText;
  final List<String> items;
  final String notes;
  final bool isDraft;
  final bool verifiedByPharmacist;
  final String verifiedByName;
  final DateTime createdAt;

  String get title => items.isNotEmpty
      ? items.first
      : (localImageName.isNotEmpty ? localImageName : 'Prescription');

  factory SavedPrescription.fromMap(Map<String, dynamic> map, String id) {
    return SavedPrescription(
      id: id,
      localImageName: (map['localImageName'] as String?) ?? '',
      rawText: (map['rawText'] as String?) ?? '',
      items: parseStringList(map['items']),
      notes: (map['notes'] as String?) ?? '',
      isDraft: (map['isDraft'] as bool?) ?? true,
      verifiedByPharmacist: (map['verifiedByPharmacist'] as bool?) ?? false,
      verifiedByName: (map['verifiedByName'] as String?) ?? '',
      createdAt: parseDateTime(map['createdAt']) ?? DateTime.now(),
    );
  }

  Map<String, dynamic> toMap() {
    // Never include imageUrl or imageBase64.
    return {
      'localImageName': localImageName,
      'rawText': rawText,
      'items': items,
      'notes': notes,
      'isDraft': isDraft,
      'verifiedByPharmacist': verifiedByPharmacist,
      'verifiedByName': verifiedByName,
      'createdAt': toTimestamp(createdAt),
    };
  }
}
