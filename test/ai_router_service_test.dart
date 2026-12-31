import 'package:flutter_test/flutter_test.dart';

import 'package:action_gem/core/errors/app_exception.dart';
import 'package:action_gem/features/ai_orchestrator/data/ai_provider_client.dart';
import 'package:action_gem/features/ai_orchestrator/data/ai_router_service.dart';
import 'package:action_gem/features/settings/models/app_settings.dart';

class _FakeClient implements AiProviderClient {
  @override
  final AiProviderKind provider;
  final Future<String> Function(
    AiCompletionRequest request, {
    required String model,
    required String apiKey,
  }) handler;

  _FakeClient(this.provider, this.handler);

  @override
  Future<String> complete(
    AiCompletionRequest request, {
    required String model,
    required String apiKey,
  }) {
    return handler(request, model: model, apiKey: apiKey);
  }
}

void main() {
  test('fallback da Gemini a OpenAI su quota esaurita e log tentativi', () async {
    final gemini = _FakeClient(
      AiProviderKind.gemini,
      (req, {required model, required apiKey}) async {
        throw const AppException(
          code: 'QUOTA_EXHAUSTED',
          category: AppErrorCategory.quota,
          userMessage: 'Quota Gemini esaurita',
          isRetryable: true,
        );
      },
    );

    final openai = _FakeClient(
      AiProviderKind.openai,
      (req, {required model, required apiKey}) async {
        return '{"target_files":["lib/app.dart"],"new_files":[],"reasoning":"ok","confidence":0.9}';
      },
    );

    final router = AiRouterService(
      clients: <AiProviderKind, AiProviderClient>{
        AiProviderKind.gemini: gemini,
        AiProviderKind.openai: openai,
      },
    );

    final settings = AppSettings.defaults().copyWith(
      preferredProvider: AiProviderKind.gemini,
      preferredModel: 'gemini-3.5-flash-lite',
      autoFallbackOnQuota: true,
    );

    const secrets = SecretsBundle(
      githubPat: '',
      geminiApiKey: 'gem-key',
      openAiApiKey: 'oai-key',
      anthropicApiKey: '',
    );

    final plan = await router.selectFilesForTask(
      settings: settings,
      secrets: secrets,
      userTask: 'Aggiorna navigazione',
      descriptor: null,
      repoFilePaths: const ['lib/app.dart'],
    );

    final logs = router.lastAttemptLogs;
    expect(plan.targetFiles, ['lib/app.dart']);
    expect(logs.length, 3);
    expect(logs.first.succeeded, isFalse);
    expect(logs.last.succeeded, isTrue);
    expect(logs.last.model, contains('openai'));
  });
}