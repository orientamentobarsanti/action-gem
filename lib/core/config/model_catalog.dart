import 'package:action_gem/features/settings/models/app_settings.dart';

class ModelRouteSpec {
  final AiProviderKind provider;
  final String modelId;
  final int maxContextTokens;
  final int priority;
  final String note;

  const ModelRouteSpec({
    required this.provider,
    required this.modelId,
    required this.maxContextTokens,
    required this.priority,
    this.note = '',
  });

  String get qualifiedName => '${provider.name}:$modelId';
}

class ModelCatalog {
  const ModelCatalog._();

  static const List<ModelRouteSpec> defaultChain = [
    ModelRouteSpec(
      provider: AiProviderKind.gemini,
      modelId: 'gemini-3.5-flash-lite',
      maxContextTokens: 1000000,
      priority: 1,
      note: 'Veloce, contesto ampio, ottimo per mapping descrittore.',
    ),
    ModelRouteSpec(
      provider: AiProviderKind.gemini,
      modelId: 'gemini-3.6-flash',
      maxContextTokens: 1000000,
      priority: 2,
      note: 'Ragionamento profondo su fix multi-file.',
    ),
    ModelRouteSpec(
      provider: AiProviderKind.openai,
      modelId: 'gpt-4.1-mini',
      maxContextTokens: 128000,
      priority: 3,
      note: 'Fallback rapido su quota/rate-limit Gemini.',
    ),
    ModelRouteSpec(
      provider: AiProviderKind.anthropic,
      modelId: 'claude-3-7-sonnet-latest',
      maxContextTokens: 200000,
      priority: 4,
      note: 'Fallback finale per sintesi codice e patch.',
    ),
  ];

  static List<ModelRouteSpec> buildOrderedChain({
    required AiProviderKind preferredProvider,
    required String preferredModel,
    required bool autoFallback,
  }) {
    final cleanModel = preferredModel.trim();
    final primary = ModelRouteSpec(
      provider: preferredProvider,
      modelId: cleanModel.isEmpty ? 'gemini-3.5-flash-lite' : cleanModel,
      maxContextTokens:
          preferredProvider == AiProviderKind.gemini ? 1000000 : 128000,
      priority: 0,
      note: 'Modello selezionato dall\'utente.',
    );

    if (!autoFallback) {
      return [primary];
    }

    final result = <ModelRouteSpec>[primary];
    for (final spec in defaultChain) {
      final isDuplicate =
          spec.provider == primary.provider && spec.modelId == primary.modelId;
      if (!isDuplicate) {
        result.add(spec);
      }
    }
    return result;
  }
}
