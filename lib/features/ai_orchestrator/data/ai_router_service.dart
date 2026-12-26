import 'package:action_gem/core/config/model_catalog.dart';
import 'package:action_gem/core/errors/app_exception.dart';
import 'package:action_gem/core/errors/error_mapper.dart';
import 'package:action_gem/features/github_repo/models/repo_models.dart';
import 'package:action_gem/features/settings/models/app_settings.dart';

import '../models/ai_fix_plan.dart';
import 'ai_provider_client.dart';

class AiRouteAttemptLog {
  final String model;
  final bool succeeded;
  final String? errorCode;
  final String? errorMessage;

  const AiRouteAttemptLog({
    required this.model,
    required this.succeeded,
    this.errorCode,
    this.errorMessage,
  });
}

class AiRouterService {
  final Map<AiProviderKind, AiProviderClient> _clients;
  final List<AiRouteAttemptLog> _lastLogs = <AiRouteAttemptLog>[];

  AiRouterService({Map<AiProviderKind, AiProviderClient>? clients})
      : _clients = clients ??
            <AiProviderKind, AiProviderClient>{
              AiProviderKind.gemini: GeminiProviderClient(),
              AiProviderKind.openai: OpenAiProviderClient(),
              AiProviderKind.anthropic: AnthropicProviderClient(),
            };

  List<AiRouteAttemptLog> get lastAttemptLogs => List.unmodifiable(_lastLogs);

  Future<AiFileSelectionPlan> selectFilesForTask({
    required AppSettings settings,
    required SecretsBundle secrets,
    required String userTask,
    required RepoDescriptor? descriptor,
    required List<String> repoFilePaths,
  }) async {
    const systemPrompt = '''
Sei un architetto software. Analizza la richiesta dell'utente e il descrittore del repository.
Rispondi ESCLUSIVAMENTE con un oggetto JSON valido con questo schema:
{
  "target_files": ["percorso/file_esistente.dart"],
  "new_files": ["percorso/nuovo_file.dart"],
  "reasoning": "spiegazione breve",
  "confidence": 0.85
}
Non includere testo fuori dal JSON.
''';

    final descriptorSummary = _formatDescriptor(descriptor, repoFilePaths);
    final userPrompt = '''
Task utente:
$userTask

Contesto repository (${settings.owner}/${settings.repo}@${settings.branch}):
$descriptorSummary
''';

    final routed = await _executeWithFallback(
      settings: settings,
      secrets: secrets,
      systemPrompt: systemPrompt,
      userPrompt: userPrompt,
      maxOutputTokens: 2048,
      temperature: 0.1,
    );

    final jsonMap = JsonPayloadExtractor.parseObject(routed.rawText);
    return AiFileSelectionPlan.fromJson(jsonMap);
  }

  Future<AiFixGenerationResult> generateFixChanges({
    required AppSettings settings,
    required SecretsBundle secrets,
    required String userTask,
    required Map<String, String> existingFilesContent,
    required List<String> plannedNewFiles,
    required RepoDescriptor? descriptor,
  }) async {
    const systemPrompt = '''
Sei un ingegnere senior. Genera le modifiche complete ai file richiesti e, se necessario, nuovi file.
Rispondi ESCLUSIVAMENTE con un oggetto JSON valido con questo schema:
{
  "commit_message": "fix: descrizione sintetica",
  "summary": "riassunto delle modifiche",
  "changes": [
    {
      "path": "percorso/file.dart",
      "action": "modify",
      "reason": "motivo",
      "content": "contenuto completo del file"
    }
  ]
}
Usa action "create" per i file nuovi e "modify" per quelli esistenti.
''';

    final filesBlock = StringBuffer();
    existingFilesContent.forEach((path, content) {
      filesBlock.writeln('=== FILE ESISTENTE: $path ===');
      filesBlock.writeln(content);
      filesBlock.writeln();
    });

    if (plannedNewFiles.isNotEmpty) {
      filesBlock.writeln('=== NUOVI FILE SUGGERITI ===');
      for (final p in plannedNewFiles) {
        filesBlock.writeln('- $p');
      }
      filesBlock.writeln();
    }

    final userPrompt = '''
Task utente:
$userTask

Descrittore sintetico:
${_formatDescriptor(descriptor, existingFilesContent.keys.toList())}

Contenuto file:
$filesBlock
''';

    final routed = await _executeWithFallback(
      settings: settings,
      secrets: secrets,
      systemPrompt: systemPrompt,
      userPrompt: userPrompt,
      maxOutputTokens: 8192,
      temperature: 0.2,
    );

    final jsonMap = JsonPayloadExtractor.parseObject(routed.rawText);
    return AiFixGenerationResult.fromJson(jsonMap, modelUsed: routed.modelUsed);
  }

  Future<({String rawText, String modelUsed})> _executeWithFallback({
    required AppSettings settings,
    required SecretsBundle secrets,
    required String systemPrompt,
    required String userPrompt,
    required int maxOutputTokens,
    required double temperature,
  }) async {
    _lastLogs.clear();

    final chain = ModelCatalog.buildOrderedChain(
      preferredProvider: settings.preferredProvider,
      preferredModel: settings.preferredModel,
      autoFallback: settings.autoFallbackOnQuota,
    );

    final estimatedTokens =
        ((systemPrompt.length + userPrompt.length) / 4).ceil();
    AppException? lastException;

    for (final route in chain) {
      final apiKey = _keyForProvider(secrets, route.provider);
      if (apiKey.trim().isEmpty) {
        _lastLogs.add(
          AiRouteAttemptLog(
            model: route.qualifiedName,
            succeeded: false,
            errorCode: 'MISSING_KEY',
            errorMessage: 'Chiave assente per ${route.provider.label}',
          ),
        );
        continue;
      }

      if (estimatedTokens > route.maxContextTokens) {
        lastException = AppException(
          category: AppErrorCategory.quota,
          code: 'CONTEXT_WINDOW_EXCEEDED',
          userMessage:
              'Contesto stimato (~$estimatedTokens token) oltre il limite di ${route.qualifiedName}.',
          suggestion:
              'Seleziona meno file o passa a un modello con contesto maggiore.',
          isRetryable: true,
        );
        _lastLogs.add(
          AiRouteAttemptLog(
            model: route.qualifiedName,
            succeeded: false,
            errorCode: lastException.code,
            errorMessage: lastException.userMessage,
          ),
        );
        if (!settings.autoFallbackOnQuota) break;
        continue;
      }

      final client = _clients[route.provider];
      if (client == null) continue;

      try {
        final rawText = await client.complete(
          AiCompletionRequest(
            systemPrompt: systemPrompt,
            userPrompt: userPrompt,
            temperature: temperature,
            maxOutputTokens: maxOutputTokens,
          ),
          model: route.modelId,
          apiKey: apiKey,
        );

        _lastLogs.add(
          AiRouteAttemptLog(model: route.qualifiedName, succeeded: true),
        );
        return (rawText: rawText, modelUsed: route.qualifiedName);
      } catch (e, st) {
        final appEx = ErrorMapper.fromAny(
          e,
          context: route.qualifiedName,
          stackTrace: st,
        );
        lastException = appEx;
        _lastLogs.add(
          AiRouteAttemptLog(
            model: route.qualifiedName,
            succeeded: false,
            errorCode: appEx.code,
            errorMessage: appEx.userMessage,
          ),
        );

        final shouldFallback = settings.autoFallbackOnQuota &&
            (appEx.isRetryable ||
                appEx.category == AppErrorCategory.quota ||
                appEx.category == AppErrorCategory.parsing);

        if (!shouldFallback) {
          rethrow;
        }
      }
    }

    throw lastException ??
        const AppException(
          category: AppErrorCategory.auth,
          code: 'ALL_AI_ROUTES_FAILED',
          userMessage: 'Nessun provider AI disponibile o configurato.',
          suggestion: 'Controlla le API key nelle Impostazioni e riprova.',
        );
  }

  String _keyForProvider(SecretsBundle secrets, AiProviderKind provider) {
    switch (provider) {
      case AiProviderKind.gemini:
        return secrets.geminiApiKey;
      case AiProviderKind.openai:
        return secrets.openAiApiKey;
      case AiProviderKind.anthropic:
        return secrets.anthropicApiKey;
    }
  }

  String _formatDescriptor(
    RepoDescriptor? descriptor,
    List<String> fallbackPaths,
  ) {
    if (descriptor != null && !descriptor.isEmpty) {
      final buf = StringBuffer();
      if (descriptor.summary.isNotEmpty) {
        buf.writeln('Sintesi: ${descriptor.summary}');
      }
      for (final entry in descriptor.files.values.take(150)) {
        final feats =
            entry.features.isEmpty ? '' : ' [${entry.features.join(", ")}]';
        buf.writeln('- ${entry.path}: ${entry.role}$feats');
      }
      return buf.toString();
    }
    return fallbackPaths.take(150).map((p) => '- $p').join('\n');
  }
}