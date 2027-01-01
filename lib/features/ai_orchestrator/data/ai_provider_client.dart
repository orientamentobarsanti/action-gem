import 'dart:convert';

import 'package:dio/dio.dart';

import 'package:action_gem/core/errors/app_exception.dart';
import 'package:action_gem/core/errors/error_mapper.dart';
import 'package:action_gem/features/settings/models/app_settings.dart';

class AiCompletionRequest {
  final String systemPrompt;
  final String userPrompt;
  final double temperature;
  final int maxOutputTokens;

  const AiCompletionRequest({
    required this.systemPrompt,
    required this.userPrompt,
    this.temperature = 0.2,
    this.maxOutputTokens = 8192,
  });
}

abstract class AiProviderClient {
  AiProviderKind get provider;
  Future<String> complete(
    AiCompletionRequest request, {
    required String model,
    required String apiKey,
  });
}

class GeminiProviderClient implements AiProviderClient {
  final Dio _dio;

  GeminiProviderClient({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 30),
                receiveTimeout: const Duration(seconds: 120),
              ),
            );

  @override
  AiProviderKind get provider => AiProviderKind.gemini;

  @override
  Future<String> complete(
    AiCompletionRequest request, {
    required String model,
    required String apiKey,
  }) async {
    if (apiKey.trim().isEmpty) {
      throw const AppException(
        code: 'MISSING_GEMINI_KEY',
        category: AppErrorCategory.auth,
        userMessage: 'API key Gemini mancante.',
        suggestion: 'Inserisci la chiave Gemini in Impostazioni.',
      );
    }

    try {
      final response = await _dio.post(
        'https://generativelanguage.googleapis.com/v1beta/models/$model:generateContent',
        queryParameters: <String, dynamic>{'key': apiKey.trim()},
        data: <String, dynamic>{
          'systemInstruction': <String, dynamic>{
            'parts': [
              <String, dynamic>{'text': request.systemPrompt},
            ],
          },
          'contents': [
            <String, dynamic>{
              'role': 'user',
              'parts': [
                <String, dynamic>{'text': request.userPrompt},
              ],
            },
          ],
          'generationConfig': <String, dynamic>{
            'temperature': request.temperature,
            'maxOutputTokens': request.maxOutputTokens,
            'responseMimeType': 'application/json',
          },
        },
      );

      final data = _asJsonMap(response.data);
      final candidates =
          (data['candidates'] as List<dynamic>? ?? const <dynamic>[]);
      if (candidates.isEmpty) {
        throw const AppException(
          code: 'GEMINI_EMPTY_CANDIDATES',
          category: AppErrorCategory.parsing,
          userMessage: 'Gemini non ha restituito alcun candidato.',
          isRetryable: true,
        );
      }

      final first = _asJsonMap(candidates.first);
      final finishReason =
          (first['finishReason'] as String? ?? '').toUpperCase();
      final content = _asJsonMap(first['content']);
      final parts = (content['parts'] as List<dynamic>? ?? const <dynamic>[]);
      final text = parts
          .whereType<Map>()
          .map<String>((p) => p['text']?.toString() ?? '')
          .join('')
          .trim();

      if (finishReason == 'MAX_TOKENS') {
        throw AppException(
          code: 'MAX_TOKENS',
          category: AppErrorCategory.quota,
          userMessage:
              'Risposta Gemini troncata per limite token (MAX_TOKENS).',
          suggestion:
              'Riduci i file target o passa a un modello con finestra maggiore.',
          isRetryable: true,
          cause: text,
        );
      }

      if (text.isEmpty) {
        throw const AppException(
          code: 'GEMINI_EMPTY_TEXT',
          category: AppErrorCategory.parsing,
          userMessage: 'Risposta testuale vuota da Gemini.',
          isRetryable: true,
        );
      }

      return text;
    } catch (e, st) {
      throw ErrorMapper.map(e, st);
    }
  }
}

Map<String, dynamic> _asJsonMap(dynamic raw) {
  if (raw is Map<String, dynamic>) return raw;
  if (raw is Map) {
    return raw.map((k, v) => MapEntry(k.toString(), v));
  }
  if (raw is String && raw.trim().isNotEmpty) {
    final decoded = jsonDecode(raw);
    if (decoded is Map<String, dynamic>) return decoded;
    if (decoded is Map) {
      return decoded.map((k, v) => MapEntry(k.toString(), v));
    }
  }
  return const <String, dynamic>{};
}

class OpenAiProviderClient implements AiProviderClient {
  final Dio _dio;

  OpenAiProviderClient({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 30),
                receiveTimeout: const Duration(seconds: 120),
              ),
            );

  @override
  AiProviderKind get provider => AiProviderKind.openai;

  @override
  Future<String> complete(
    AiCompletionRequest request, {
    required String model,
    required String apiKey,
  }) async {
    if (apiKey.trim().isEmpty) {
      throw const AppException(
        code: 'MISSING_OPENAI_KEY',
        category: AppErrorCategory.auth,
        userMessage: 'API key OpenAI mancante.',
        suggestion: 'Inserisci la chiave OpenAI in Impostazioni.',
      );
    }

    try {
      final response = await _dio.post(
        'https://api.openai.com/v1/chat/completions',
        options: Options(
          headers: <String, dynamic>{
            'Authorization': 'Bearer ${apiKey.trim()}',
            'Content-Type': 'application/json',
          },
        ),
        data: <String, dynamic>{
          'model': model,
          'temperature': request.temperature,
          'max_tokens': request.maxOutputTokens,
          'response_format': <String, dynamic>{'type': 'json_object'},
          'messages': [
            <String, dynamic>{'role': 'system', 'content': request.systemPrompt},
            <String, dynamic>{'role': 'user', 'content': request.userPrompt},
          ],
        },
      );

      final data = _asJsonMap(response.data);
      final choices =
          (data['choices'] as List<dynamic>? ?? const <dynamic>[]);
      if (choices.isEmpty) {
        throw const AppException(
          code: 'OPENAI_EMPTY_CHOICES',
          category: AppErrorCategory.parsing,
          userMessage: 'OpenAI non ha restituito scelte.',
          isRetryable: true,
        );
      }

      final first = _asJsonMap(choices.first);
      final finishReason =
          (first['finish_reason'] as String? ?? '').toLowerCase();
      final message = _asJsonMap(first['message']);
      final text = (message['content']?.toString() ?? '').trim();

      if (finishReason == 'length') {
        throw AppException(
          code: 'MAX_TOKENS',
          category: AppErrorCategory.quota,
          userMessage: 'Risposta OpenAI troncata per limite token.',
          isRetryable: true,
          cause: text,
        );
      }

      if (text.isEmpty) {
        throw const AppException(
          code: 'OPENAI_EMPTY_TEXT',
          category: AppErrorCategory.parsing,
          userMessage: 'Risposta vuota da OpenAI.',
          isRetryable: true,
        );
      }

      return text;
    } catch (e, st) {
      throw ErrorMapper.map(e, st);
    }
  }
}

class AnthropicProviderClient implements AiProviderClient {
  final Dio _dio;

  AnthropicProviderClient({Dio? dio})
      : _dio = dio ??
            Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 30),
                receiveTimeout: const Duration(seconds: 120),
              ),
            );

  @override
  AiProviderKind get provider => AiProviderKind.anthropic;

  @override
  Future<String> complete(
    AiCompletionRequest request, {
    required String model,
    required String apiKey,
  }) async {
    if (apiKey.trim().isEmpty) {
      throw const AppException(
        code: 'MISSING_ANTHROPIC_KEY',
        category: AppErrorCategory.auth,
        userMessage: 'API key Anthropic mancante.',
        suggestion: 'Inserisci la chiave Anthropic in Impostazioni.',
      );
    }

    try {
      final response = await _dio.post(
        'https://api.anthropic.com/v1/messages',
        options: Options(
          headers: <String, dynamic>{
            'x-api-key': apiKey.trim(),
            'anthropic-version': '2023-06-01',
            'Content-Type': 'application/json',
          },
        ),
        data: <String, dynamic>{
          'model': model,
          'max_tokens': request.maxOutputTokens,
          'temperature': request.temperature,
          'system': request.systemPrompt,
          'messages': [
            <String, dynamic>{'role': 'user', 'content': request.userPrompt},
          ],
        },
      );

      final data = _asJsonMap(response.data);
      final stopReason = (data['stop_reason'] as String? ?? '').toLowerCase();
      final content =
          (data['content'] as List<dynamic>? ?? const <dynamic>[]);
      final text = content
          .whereType<Map>()
          .where((b) => b['type'] == 'text')
          .map<String>((b) => b['text']?.toString() ?? '')
          .join('')
          .trim();

      if (stopReason == 'max_tokens') {
        throw AppException(
          code: 'MAX_TOKENS',
          category: AppErrorCategory.quota,
          userMessage: 'Risposta Anthropic troncata per limite token.',
          isRetryable: true,
          cause: text,
        );
      }

      if (text.isEmpty) {
        throw const AppException(
          code: 'ANTHROPIC_EMPTY_TEXT',
          category: AppErrorCategory.parsing,
          userMessage: 'Risposta vuota da Anthropic.',
          isRetryable: true,
        );
      }

      return text;
    } catch (e, st) {
      throw ErrorMapper.map(e, st);
    }
  }
}
