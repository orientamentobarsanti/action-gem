import 'dart:convert';

import 'package:action_gem/core/errors/app_exception.dart';

class AiFileSelectionPlan {
  final List<String> targetFiles;
  final List<String> plannedNewFiles;
  final String reasoning;
  final double confidence;

  const AiFileSelectionPlan({
    required this.targetFiles,
    required this.plannedNewFiles,
    required this.reasoning,
    this.confidence = 0.5,
  });

  factory AiFileSelectionPlan.fromJson(Map<String, dynamic> json) {
    final targets =
        _readStringList(json['target_files'] ?? json['targetFiles']);
    final newFiles = _readStringList(json['new_files'] ?? json['newFiles']);
    final reasoning =
        (json['reasoning'] ?? json['summary'] ?? '').toString().trim();
    final rawConf = json['confidence'];
    final confidence = rawConf is num
        ? rawConf.toDouble().clamp(0.0, 1.0)
        : double.tryParse(rawConf?.toString() ?? '')?.clamp(0.0, 1.0) ?? 0.5;

    return AiFileSelectionPlan(
      targetFiles: targets,
      plannedNewFiles: newFiles,
      reasoning: reasoning,
      confidence: confidence,
    );
  }

  static List<String> _readStringList(dynamic raw) {
    if (raw is! List) return const [];
    final out = <String>[];
    for (final item in raw) {
      final s = item?.toString().trim() ?? '';
      if (s.isNotEmpty && !out.contains(s)) {
        out.add(s);
      }
    }
    return out;
  }
}

enum AiChangeAction {
  modify,
  create,
}

class AiProposedFileChange {
  final String path;
  final AiChangeAction action;
  final String content;
  final String reason;

  const AiProposedFileChange({
    required this.path,
    required this.action,
    required this.content,
    this.reason = '',
  });

  factory AiProposedFileChange.fromJson(Map<String, dynamic> json) {
    final path = (json['path'] ?? '').toString().trim();
    if (path.isEmpty) {
      throw const AppException(
        category: AppErrorCategory.parsing,
        code: 'AI_CHANGE_MISSING_PATH',
        userMessage: 'L\'AI ha proposto una modifica senza percorso file.',
        suggestion: 'Riprova la richiesta o riduci il numero di file target.',
      );
    }

    final rawAction = (json['action'] ?? json['type'] ?? 'modify')
        .toString()
        .toLowerCase()
        .trim();
    final action =
        (rawAction == 'create' || rawAction == 'new' || rawAction == 'add')
            ? AiChangeAction.create
            : AiChangeAction.modify;

    final content = (json['content'] ?? json['code'] ?? '').toString();
    final reason =
        (json['reason'] ?? json['explanation'] ?? '').toString().trim();

    return AiProposedFileChange(
      path: path,
      action: action,
      content: content,
      reason: reason,
    );
  }
}

class AiFixGenerationResult {
  final String commitMessage;
  final String summary;
  final List<AiProposedFileChange> changes;
  final String modelUsed;

  const AiFixGenerationResult({
    required this.commitMessage,
    required this.summary,
    required this.changes,
    required this.modelUsed,
  });

  factory AiFixGenerationResult.fromJson(
    Map<String, dynamic> json, {
    required String modelUsed,
  }) {
    final rawChanges = json['changes'] ?? json['files'];
    if (rawChanges is! List) {
      throw const AppException(
        category: AppErrorCategory.parsing,
        code: 'AI_INVALID_CHANGES_SCHEMA',
        userMessage: 'Risposta AI priva della lista "changes".',
        suggestion: 'Verifica il prompt o riprova con un modello di fallback.',
      );
    }

    final changes = <AiProposedFileChange>[];
    for (final entry in rawChanges) {
      if (entry is Map<String, dynamic>) {
        changes.add(AiProposedFileChange.fromJson(entry));
      } else if (entry is Map) {
        changes.add(
          AiProposedFileChange.fromJson(
            entry.map((k, v) => MapEntry(k.toString(), v)),
          ),
        );
      }
    }

    final summary =
        (json['summary'] ?? json['explanation'] ?? '').toString().trim();
    final commitMessage = (json['commit_message'] ??
            json['commitMessage'] ??
            'fix(action_gem): ${summary.isEmpty ? "aggiornamento AI" : summary}')
        .toString()
        .trim();

    return AiFixGenerationResult(
      commitMessage: commitMessage,
      summary: summary,
      changes: changes,
      modelUsed: modelUsed,
    );
  }
}

class JsonPayloadExtractor {
  const JsonPayloadExtractor._();

  static Map<String, dynamic> parseObject(String rawText) {
    final trimmed = rawText.trim();
    if (trimmed.isEmpty) {
      throw const AppException(
        category: AppErrorCategory.parsing,
        code: 'EMPTY_AI_RESPONSE',
        userMessage: 'Il modello AI ha restituito una risposta vuota.',
        suggestion: 'Riprova o passa a un modello di fallback.',
      );
    }

    final candidates = <String>[
      trimmed,
      _stripMarkdownFences(trimmed),
      _extractBraceSlice(trimmed),
    ];

    for (final candidate in candidates) {
      if (candidate.isEmpty) continue;
      try {
        final decoded = jsonDecode(candidate);
        if (decoded is Map<String, dynamic>) {
          return decoded;
        }
        if (decoded is Map) {
          return decoded.map((k, v) => MapEntry(k.toString(), v));
        }
      } catch (_) {
        // Prova il candidato successivo.
      }
    }

    throw const AppException(
      category: AppErrorCategory.parsing,
      code: 'AI_JSON_PARSE_FAILED',
      userMessage: 'Impossibile estrarre un oggetto JSON valido dalla risposta AI.',
      suggestion:
          'Il modello potrebbe aver troncato l\'output per limiti di token.',
    );
  }

  static String _stripMarkdownFences(String text) {
    final fenceRegex =
        RegExp(r'^```(?:json)?\s*([\s\S]*?)\s*```$', multiLine: true);
    final match = fenceRegex.firstMatch(text);
    return match?.group(1)?.trim() ?? text;
  }

  static String _extractBraceSlice(String text) {
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start == -1 || end == -1 || end <= start) return '';
    return text.substring(start, end + 1);
  }
}
