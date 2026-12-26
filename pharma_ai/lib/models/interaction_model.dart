import 'model_helpers.dart';

enum InteractionSeverity {
  mild,
  moderate,
  severe;

  static InteractionSeverity fromString(String? value) {
    switch (value?.toLowerCase()) {
      case 'severe':
      case 'high':
        return InteractionSeverity.severe;
      case 'moderate':
      case 'medium':
        return InteractionSeverity.moderate;
      default:
        return InteractionSeverity.mild;
    }
  }
}

/// Result returned by the AI failover chain drug interaction check.
class DrugInteractionResult {
  const DrugInteractionResult({
    required this.id,
    required this.medicines,
    required this.severity,
    required this.summary,
    this.sideEffectsMedA = const [],
    this.sideEffectsMedB = const [],
    this.combinedSideEffects = const [],
    this.warnings = const [],
    this.clinicalGuidance = '',
    this.whenToSeekHelp = '',
    this.disclaimer = '',
    this.provider = '',
    this.model = '',
  });

  final String id;
  final List<String> medicines;
  final InteractionSeverity severity;
  final String summary;
  final List<String> sideEffectsMedA;
  final List<String> sideEffectsMedB;
  final List<String> combinedSideEffects;
  final List<String> warnings;
  final String clinicalGuidance;
  final String whenToSeekHelp;
  final String disclaimer;
  final String provider;
  final String model;

  factory DrugInteractionResult.fromMap(Map<String, dynamic> map, [String id = '']) {
    return DrugInteractionResult(
      id: (map['id'] as String?) ?? id,
      medicines: parseStringList(map['medicines']),
      severity: InteractionSeverity.fromString(map['severity'] as String?),
      summary: (map['description'] as String?) ??
          (map['summary'] as String?) ??
          '',
      sideEffectsMedA: parseStringList(map['sideEffectsMedA']),
      sideEffectsMedB: parseStringList(map['sideEffectsMedB']),
      combinedSideEffects: parseStringList(map['combinedSideEffects']),
      warnings: parseStringList(map['warnings']),
      clinicalGuidance: (map['recommendation'] as String?) ??
          (map['clinicalGuidance'] as String?) ??
          '',
      whenToSeekHelp: (map['whenToSeekHelp'] as String?) ?? '',
      disclaimer: (map['disclaimer'] as String?) ?? '',
      provider: (map['provider'] as String?) ?? '',
      model: (map['model'] as String?) ?? '',
    );
  }
}
