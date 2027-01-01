import 'package:action_gem/core/config/model_catalog.dart';
import 'package:action_gem/core/errors/app_exception.dart';
import 'package:action_gem/core/errors/error_mapper.dart';
import 'package:action_gem/features/github_repo/models/repo_models.dart';
import 'package:action_gem/features/settings/models/app_settings.dart';

import '../models/ai_fix_plan.dart';
import 'ai_provider_client.dart';

enum AiFailureKind {
  missingKey,
  contextWindowExceeded,
  maxTokens,
  quotaExhausted,
  serverOverloaded,
  parsing,
  other,
}

class AiRouteAttemptLog {
  final String model;
  final bool succeeded;
  final String? errorCode;
  final String? errorMessage;
  final AiFailureKind? failureKind;

  const AiRouteAttemptLog({
    required this.model,
    required this.succeeded,
    this.errorCode,
    this.errorMessage,
    this.failureKind,
  });

  String get shortStatus {
    if (succeeded) return 'OK $model';
    final tag = switch (failureKind) {
      AiFailureKind.serverOverloaded => 'OVERLOADED',
      AiFailureKind.quotaExhausted => 'QUOTA',
      AiFailureKind.maxTokens => 'MAX_TOKENS',
      AiFailureKind.contextWindowExceeded => 'CTX_LIMIT',
      AiFailureKind.parsing => 'JSON_ERR',
      AiFailureKind.missingKey => 'NO_KEY',
      AiFailureKind.other || null => errorCode ?? 'ERR',
    };
    return 'FAIL $model ($tag)';
  }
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

    final routed = await _executeWithFallback<AiFileSelectionPlan>(
      settings: settings,
      secrets: secrets,
      systemPrompt: systemPrompt,
      userPrompt: userPrompt,
      maxOutputTokens: 2048,
      temperature: 0.1,
      parser: (rawText, _) {
        final jsonMap = JsonPayloadExtractor.parseObject(rawText);
        return AiFileSelectionPlan.fromJson(jsonMap);
      },
    );

    return routed;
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
Regole obbligatorie:
- Restituisci SEMPRE il contenuto completo e sintatticamente valido di ogni file (nessun troncamento, nessuna ellissi "...", parentesi (), {}, [] bilanciate, punti e virgola ";" completi).
- Non avvolgere il campo "content" in fence Markdown (niente ```).
- Rispondi ESCLUSIVAMENTE con un oggetto JSON valido con questo schema:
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

    return _executeWithFallback<AiFixGenerationResult>(
      settings: settings,
      secrets: secrets,
      systemPrompt: systemPrompt,
      userPrompt: userPrompt,
      maxOutputTokens: 8192,
      temperature: 0.2,
      parser: (rawText, modelUsed) {
        final jsonMap = JsonPayloadExtractor.parseObject(rawText);
        final result =
            AiFixGenerationResult.fromJson(jsonMap, modelUsed: modelUsed);
        final integrityErrors =
            CodeIntegrityValidator.validateChanges(result.changes);
        if (integrityErrors.isNotEmpty) {
          throw AppException(
            category: AppErrorCategory.parsing,
            code: 'AI_INCOMPLETE_CODE',
            userMessage:
                'Codice AI incompleto o non valido: ${integrityErrors.join(" | ")}',
            suggestion:
                'Riprova con meno file per richiesta o usa un modello di fallback.',
            isRetryable: true,
          );
        }
        return result;
      },
    );
  }

  Future<T> _executeWithFallback<T>({
    required AppSettings settings,
    required SecretsBundle secrets,
    required String systemPrompt,
    required String userPrompt,
    required int maxOutputTokens,
    required double temperature,
    required T Function(String rawText, String modelUsed) parser,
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
            failureKind: AiFailureKind.missingKey,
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
            failureKind: AiFailureKind.contextWindowExceeded,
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

        final parsed = parser(rawText, route.qualifiedName);
        _lastLogs.add(
          AiRouteAttemptLog(model: route.qualifiedName, succeeded: true),
        );
        return parsed;
      } catch (e, st) {
        final rawEx = ErrorMapper.fromAny(
          e,
          context: route.qualifiedName,
          stackTrace: st,
        );
        final classified = _classifyFailure(rawEx);
        lastException = classified.exception;

        _lastLogs.add(
          AiRouteAttemptLog(
            model: route.qualifiedName,
            succeeded: false,
            errorCode: classified.exception.code,
            errorMessage: classified.exception.userMessage,
            failureKind: classified.kind,
          ),
        );

        final shouldFallback = settings.autoFallbackOnQuota &&
            (classified.kind == AiFailureKind.serverOverloaded ||
                classified.kind == AiFailureKind.quotaExhausted ||
                classified.kind == AiFailureKind.maxTokens ||
                classified.kind == AiFailureKind.contextWindowExceeded ||
                classified.kind == AiFailureKind.parsing ||
                classified.exception.isRetryable);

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

  ({AiFailureKind kind, AppException exception}) _classifyFailure(
    AppException ex,
  ) {
    final code = ex.code.toUpperCase();
    final msg = '${ex.userMessage} ${ex.cause ?? ''}'.toLowerCase();

    if (code == 'MAX_TOKENS' || msg.contains('max_tokens')) {
      return (
        kind: AiFailureKind.maxTokens,
        exception: AppException(
          category: AppErrorCategory.quota,
          code: 'MAX_TOKENS',
          userMessage:
              'Limite token di output raggiunto per il modello: ${ex.userMessage}',
          suggestion:
              'Riduci i file target o passa a un modello con limite di output maggiore.',
          isRetryable: true,
          cause: ex.cause,
        ),
      );
    }

    if (code == 'CONTEXT_WINDOW_EXCEEDED') {
      return (kind: AiFailureKind.contextWindowExceeded, exception: ex);
    }

    final isOverload = code.contains('503') ||
        code.contains('529') ||
        code.contains('OVERLOADED') ||
        code.contains('UNAVAILABLE') ||
        msg.contains('overloaded') ||
        msg.contains('high demand') ||
        msg.contains('temporarily unavailable') ||
        msg.contains('server overloaded');

    if (isOverload) {
      return (
        kind: AiFailureKind.serverOverloaded,
        exception: AppException(
          category: ex.category,
          code: 'MODEL_OVERLOADED',
          userMessage:
              'Server del modello temporaneamente sovraccarico (${ex.userMessage}).',
          suggestion:
              'Riprova tra poco oppure usa il fallback su un altro modello.',
          isRetryable: true,
          cause: ex.cause,
        ),
      );
    }

    final isQuota = ex.category == AppErrorCategory.quota ||
        code.contains('429') ||
        code.contains('QUOTA') ||
        msg.contains('quota') ||
        msg.contains('resource_exhausted') ||
        msg.contains('insufficient_quota') ||
        msg.contains('billing');

    if (isQuota) {
      return (
        kind: AiFailureKind.quotaExhausted,
        exception: AppException(
          category: AppErrorCategory.quota,
          code: 'QUOTA_EXHAUSTED',
          userMessage:
              'Quota o token esauriti per questo modello (${ex.userMessage}).',
          suggestion:
              'Attendi il reset della quota o passa a un modello/provider alternativo.',
          isRetryable: true,
          cause: ex.cause,
        ),
      );
    }

    if (ex.category == AppErrorCategory.parsing) {
      return (kind: AiFailureKind.parsing, exception: ex);
    }

    return (kind: AiFailureKind.other, exception: ex);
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