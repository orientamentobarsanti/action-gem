import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:yaml/yaml.dart';

import 'package:action_gem/core/errors/app_exception.dart';

class ErrorMapper {
  const ErrorMapper._();

  static AppException map(Object error, [StackTrace? stackTrace]) {
    if (error is AppException) {
      return error;
    }

    if (error is DioException) {
      return _mapDioException(error, stackTrace);
    }

    if (error is SocketException) {
      return AppException(
        code: 'NETWORK_UNREACHABLE',
        category: AppErrorCategory.network,
        userMessage: 'Impossibile raggiungere il server di rete.',
        suggestion:
            'Controlla la connessione internet, il DNS o eventuale VPN/proxy.',
        isRetryable: true,
        cause: error,
        stackTrace: stackTrace,
      );
    }

    if (error is TimeoutException) {
      return AppException(
        code: 'REQUEST_TIMEOUT',
        category: AppErrorCategory.network,
        userMessage: 'La richiesta ha superato il tempo massimo consentito.',
        suggestion: 'Riprova tra qualche secondo o riduci il numero di file.',
        isRetryable: true,
        cause: error,
        stackTrace: stackTrace,
      );
    }

    if (error is FormatException || error is YamlException) {
      return AppException(
        code: 'INVALID_FORMAT',
        category: AppErrorCategory.parsing,
        userMessage: 'Formato JSON o YAML non valido.',
        suggestion:
            'Verifica la sintassi del file descrittore o della risposta ricevuta.',
        isRetryable: false,
        cause: error,
        stackTrace: stackTrace,
      );
    }

    return AppException(
      code: 'UNEXPECTED_ERROR',
      category: AppErrorCategory.unknown,
      userMessage: error.toString(),
      suggestion: 'Controlla i log di diagnostica e riprova.',
      isRetryable: false,
      cause: error,
      stackTrace: stackTrace,
    );
  }

  static AppException fromAny(
    Object error, {
    String? context,
    StackTrace? stackTrace,
  }) {
    final mapped = map(error, stackTrace);
    if (context == null || context.isEmpty) {
      return mapped;
    }
    return AppException(
      code: mapped.code,
      category: mapped.category,
      userMessage: '[$context] ${mapped.userMessage}',
      suggestion: mapped.suggestion,
      isRetryable: mapped.isRetryable,
      cause: mapped.cause ?? error,
      stackTrace: mapped.stackTrace ?? stackTrace,
    );
  }

  static AppException _mapDioException(
    DioException error,
    StackTrace? stackTrace,
  ) {
    switch (error.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return AppException(
          code: 'HTTP_TIMEOUT',
          category: AppErrorCategory.network,
          userMessage: 'Timeout durante la comunicazione HTTP.',
          suggestion: 'Riprova o verifica la stabilità della connessione.',
          isRetryable: true,
          cause: error,
          stackTrace: stackTrace,
        );
      case DioExceptionType.connectionError:
        return AppException(
          code: 'CONNECTION_ERROR',
          category: AppErrorCategory.network,
          userMessage: "Errore di connessione verso l'API.",
          suggestion: 'Controlla rete, firewall o configurazione proxy.',
          isRetryable: true,
          cause: error,
          stackTrace: stackTrace,
        );
      case DioExceptionType.badCertificate:
        return AppException(
          code: 'TLS_BAD_CERTIFICATE',
          category: AppErrorCategory.network,
          userMessage: 'Certificato TLS non valido o non attendibile.',
          suggestion:
              'Verifica data/ora del dispositivo, proxy HTTPS o certificati del server.',
          isRetryable: false,
          cause: error,
          stackTrace: stackTrace,
        );
      case DioExceptionType.cancel:
        return AppException(
          code: 'REQUEST_CANCELLED',
          category: AppErrorCategory.network,
          userMessage: 'Richiesta annullata.',
          isRetryable: false,
          cause: error,
          stackTrace: stackTrace,
        );
      case DioExceptionType.unknown:
        if (error.error is SocketException) {
          return map(error.error!, stackTrace);
        }
        return AppException(
          code: 'HTTP_UNKNOWN',
          category: AppErrorCategory.network,
          userMessage: error.message ?? 'Errore di rete sconosciuto.',
          suggestion: "Riprova l'operazione.",
          isRetryable: true,
          cause: error,
          stackTrace: stackTrace,
        );
      case DioExceptionType.badResponse:
        final statusCode = error.response?.statusCode ?? 0;
        final rawBody = _extractBody(error.response?.data);
        final lower = '${error.message ?? ''} $rawBody'.toLowerCase();

        if (_isMaxTokensMessage(lower)) {
          return AppException(
            code: 'MAX_TOKENS',
            category: AppErrorCategory.quota,
            userMessage:
                'Limite massimo di token di output raggiunto ($statusCode).',
            suggestion:
                'Riduci i file target o passa a un modello con limite di token maggiore.',
            isRetryable: true,
            cause: error,
            stackTrace: stackTrace,
          );
        }

        if (statusCode == 401) {
          return AppException(
            code: 'HTTP_UNAUTHORIZED',
            category: AppErrorCategory.auth,
            userMessage: 'Autenticazione fallita o token non valido (401).',
            suggestion:
                'Verifica PAT GitHub e API key AI nella schermata Impostazioni.',
            isRetryable: false,
            cause: error,
            stackTrace: stackTrace,
          );
        }

        if (statusCode == 403) {
          final isQuota = _isQuotaOrRateLimitMessage(lower);
          return AppException(
            code: isQuota ? 'QUOTA_EXHAUSTED' : 'HTTP_FORBIDDEN',
            category: isQuota ? AppErrorCategory.quota : AppErrorCategory.auth,
            userMessage: isQuota
                ? 'Quota o token esauriti per questo modello (403).'
                : 'Accesso negato (403).',
            suggestion: isQuota
                ? 'Attendi il reset o abilita il fallback su un altro modello/provider.'
                : 'Verifica i permessi del PAT (Contents e Actions Read & Write).',
            isRetryable: isQuota,
            cause: error,
            stackTrace: stackTrace,
          );
        }

        if (statusCode == 404) {
          return AppException(
            code: 'HTTP_NOT_FOUND',
            category: AppErrorCategory.notFound,
            userMessage: 'Risorsa non trovata su GitHub (404).',
            suggestion:
                'Controlla owner, nome repository, branch e percorso del file.',
            isRetryable: false,
            cause: error,
            stackTrace: stackTrace,
          );
        }

        if (statusCode == 409 || statusCode == 422) {
          return AppException(
            code: 'CONFLICT_OR_UNPROCESSABLE',
            category: AppErrorCategory.conflict,
            userMessage:
                'Conflitto o richiesta non elaborabile ($statusCode).',
            suggestion:
                'Aggiorna il branch in Repo e riprova il commit atomico.',
            isRetryable: true,
            cause: error,
            stackTrace: stackTrace,
          );
        }

        if (statusCode == 429) {
          if (_isOverloadedMessage(lower)) {
            return AppException(
              code: 'MODEL_OVERLOADED',
              category: AppErrorCategory.server,
              userMessage:
                  'Server del modello temporaneamente sovraccarico (429).',
              suggestion:
                  'Riprova tra poco oppure attiva il fallback su un altro modello.',
              isRetryable: true,
              cause: error,
              stackTrace: stackTrace,
            );
          }

          return AppException(
            code: 'QUOTA_EXHAUSTED',
            category: AppErrorCategory.quota,
            userMessage:
                'Quota o token esauriti / troppe richieste (429).',
            suggestion:
                'Attendi il reset della quota o attiva il fallback automatico su un altro modello AI.',
            isRetryable: true,
            cause: error,
            stackTrace: stackTrace,
          );
        }

        if (statusCode == 503 || statusCode == 529 || _isOverloadedMessage(lower)) {
          return AppException(
            code: 'MODEL_OVERLOADED',
            category: AppErrorCategory.server,
            userMessage:
                'Server del modello temporaneamente sovraccarico ($statusCode).',
            suggestion:
                'Riprova tra qualche istante o usa il fallback su un altro modello.',
            isRetryable: true,
            cause: error,
            stackTrace: stackTrace,
          );
        }

        if (statusCode >= 500) {
          return AppException(
            code: 'HTTP_SERVER_ERROR',
            category: AppErrorCategory.server,
            userMessage: 'Errore temporaneo del server ($statusCode).',
            suggestion: 'Riprova tra qualche istante.',
            isRetryable: true,
            cause: error,
            stackTrace: stackTrace,
          );
        }

        return AppException(
          code: 'HTTP_$statusCode',
          category: AppErrorCategory.server,
          userMessage: rawBody.isNotEmpty
              ? 'Errore HTTP $statusCode: $rawBody'
              : 'Errore HTTP $statusCode.',
          isRetryable: false,
          cause: error,
          stackTrace: stackTrace,
        );
      default:
        return AppException(
          code: 'HTTP_UNKNOWN',
          category: AppErrorCategory.network,
          userMessage: error.message ?? 'Errore HTTP non gestito.',
          suggestion: "Riprova l'operazione.",
          isRetryable: true,
          cause: error,
          stackTrace: stackTrace,
        );
    }
  }

  static bool _isMaxTokensMessage(String lower) {
    return lower.contains('max_tokens') ||
        lower.contains('max output tokens') ||
        lower.contains('finish_reason":"length') ||
        lower.contains('finishreason":"max_tokens');
  }

  static bool _isOverloadedMessage(String lower) {
    return lower.contains('overloaded') ||
        lower.contains('server overloaded') ||
        lower.contains('high demand') ||
        lower.contains('temporarily unavailable') ||
        lower.contains('unavailable');
  }

  static bool _isQuotaOrRateLimitMessage(String lower) {
    return lower.contains('quota') ||
        lower.contains('rate limit') ||
        lower.contains('exceeded') ||
        lower.contains('resource_exhausted') ||
        lower.contains('insufficient_quota') ||
        lower.contains('billing');
  }

  static String _extractBody(dynamic data) {
    if (data == null) return '';
    if (data is String) return data.trim();
    try {
      return jsonEncode(data);
    } catch (_) {
      return data.toString();
    }
  }
}