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

    final rawContent = (json['content'] ?? json['code'] ?? '').toString();
    final content = CodeIntegrityValidator.stripWrappingCodeFence(
      rawContent,
      path: path,
    );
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
      _extractBalancedObjectSlice(trimmed),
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
      isRetryable: true,
    );
  }

  static String _stripMarkdownFences(String text) {
    final fenceRegex =
        RegExp(r'```(?:json)?\s*([\s\S]*?)\s*```', caseSensitive: false);
    final match = fenceRegex.firstMatch(text);
    return match?.group(1)?.trim() ?? text;
  }

  static String _extractBalancedObjectSlice(String text) {
    final start = text.indexOf('{');
    if (start == -1) return '';

    var depth = 0;
    var inString = false;
    var escaped = false;

    for (var i = start; i < text.length; i++) {
      final ch = text[i];
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (ch == r'\') {
          escaped = true;
        } else if (ch == '"') {
          inString = false;
        }
        continue;
      }

      if (ch == '"') {
        inString = true;
      } else if (ch == '{') {
        depth++;
      } else if (ch == '}') {
        depth--;
        if (depth == 0) {
          return text.substring(start, i + 1);
        }
      }
    }

    final end = text.lastIndexOf('}');
    if (end <= start) return '';
    return text.substring(start, end + 1);
  }
}

class CodeIntegrityValidator {
  const CodeIntegrityValidator._();

  static const Set<String> _braceLanguages = {
    '.dart',
    '.js',
    '.jsx',
    '.ts',
    '.tsx',
    '.kt',
    '.kts',
    '.java',
    '.c',
    '.cc',
    '.cpp',
    '.h',
    '.hpp',
    '.cs',
    '.go',
    '.swift',
    '.css',
    '.scss',
  };

  static const Set<String> _markdownExtensions = {
    '.md',
    '.markdown',
    '.mdx',
  };

  static String _extensionOf(String path) {
    final name = path.split('/').last.split('\\').last.toLowerCase();
    final dot = name.lastIndexOf('.');
    if (dot == -1) return '';
    return name.substring(dot);
  }

  static String stripWrappingCodeFence(String content, {required String path}) {
    final ext = _extensionOf(path);
    if (_markdownExtensions.contains(ext)) return content;

    final trimmed = content.trim();
    if (!trimmed.startsWith('```') || !trimmed.endsWith('```')) {
      return content;
    }
    final firstNewline = trimmed.indexOf('\n');
    final lastFence = trimmed.lastIndexOf('```');
    if (firstNewline == -1 || lastFence <= firstNewline) {
      return content;
    }
    final opener = trimmed.substring(0, firstNewline).trim();
    if (!RegExp(r'^```[a-zA-Z0-9_+-]*$').hasMatch(opener)) {
      return content;
    }
    return trimmed.substring(firstNewline + 1, lastFence).trimRight();
  }

  static List<String> validateFile({
    required String path,
    required String content,
  }) {
    final ext = _extensionOf(path);
    final trimmed = content.trim();
    if (trimmed.isEmpty) {
      return ['contenuto vuoto'];
    }

    if (ext == '.json') {
      try {
        jsonDecode(trimmed);
        return const [];
      } catch (e) {
        return ['JSON non valido: $e'];
      }
    }

    if (!_braceLanguages.contains(ext)) {
      return const [];
    }

    return _checkBalancedDelimiters(content, isDart: ext == '.dart');
  }

  static List<String> _checkBalancedDelimiters(
    String source, {
    required bool isDart,
  }) {
    final issues = <String>[];
    final stack = <String>[];
    // Tracks quote state and brace depth when entering Dart string interpolation `${...}`.
    final interpStack = <({String quote, bool triple, int braceDepth})>[];

    var i = 0;
    final len = source.length;
    var inLineComment = false;
    var inBlockComment = false;
    String? stringQuote; // "'" or '"'
    var isTripleString = false;
    var isRawString = false;

    while (i < len) {
      final ch = source[i];
      final next = i + 1 < len ? source[i + 1] : '';

      if (inLineComment) {
        if (ch == '\n') inLineComment = false;
        i++;
        continue;
      }

      if (inBlockComment) {
        if (ch == '*' && next == '/') {
          inBlockComment = false;
          i += 2;
          continue;
        }
        i++;
        continue;
      }

      if (stringQuote != null) {
        if (!isRawString && ch == r'\') {
          i += 2;
          continue;
        }
        if (isDart && !isRawString && ch == r'$' && next == '{') {
          interpStack.add((
            quote: stringQuote,
            triple: isTripleString,
            braceDepth: stack.length,
          ));
          stack.add('{');
          stringQuote = null;
          isTripleString = false;
          isRawString = false;
          i += 2;
          continue;
        }
        if (isTripleString) {
          if (i + 2 < len &&
              ch == stringQuote &&
              source[i + 1] == stringQuote &&
              source[i + 2] == stringQuote) {
            stringQuote = null;
            isTripleString = false;
            isRawString = false;
            i += 3;
            continue;
          }
        } else if (ch == stringQuote) {
          stringQuote = null;
          isRawString = false;
          i++;
          continue;
        }
        i++;
        continue;
      }

      if (ch == '/' && next == '/') {
        inLineComment = true;
        i += 2;
        continue;
      }
      if (ch == '/' && next == '*') {
        inBlockComment = true;
        i += 2;
        continue;
      }

      // Raw string prefix in Dart: r'...' / r"..." / r'''...''' / r"""..."""
      if (isDart && ch == 'r' && (next == "'" || next == '"')) {
        final prev = i > 0 ? source[i - 1] : '';
        final isIdentPrev = prev.isNotEmpty &&
            RegExp(r'[a-zA-Z0-9_$]').hasMatch(prev);
        if (!isIdentPrev) {
          final isTriple = i + 3 < len &&
              source[i + 2] == next &&
              source[i + 3] == next;
          stringQuote = next;
          isTripleString = isTriple;
          isRawString = true;
          i += isTriple ? 4 : 2;
          continue;
        }
      }

      if (ch == "'" || ch == '"') {
        final isTriple = i + 2 < len && source[i + 1] == ch && source[i + 2] == ch;
        stringQuote = ch;
        isTripleString = isTriple;
        isRawString = false;
        i += isTriple ? 3 : 1;
        continue;
      }

      if (ch == '(' || ch == '{' || ch == '[') {
        stack.add(ch);
      } else if (ch == ')' || ch == '}' || ch == ']') {
        final expected = ch == ')'
            ? '('
            : ch == '}'
                ? '{'
                : '[';
        if (stack.isEmpty || stack.last != expected) {
          issues.add('parentesi "$ch" non bilanciata');
          break;
        }
        stack.removeLast();
        if (ch == '}' &&
            interpStack.isNotEmpty &&
            stack.length == interpStack.last.braceDepth) {
          final restored = interpStack.removeLast();
          stringQuote = restored.quote;
          isTripleString = restored.triple;
          isRawString = false;
        }
      }

      i++;
    }

    if (inBlockComment) {
      issues.add('commento /* non chiuso (possibile troncamento)');
    }
    if (stringQuote != null) {
      issues.add('stringa ($stringQuote) non chiusa (possibile troncamento)');
    }
    if (stack.isNotEmpty) {
      issues.add(
        'delimitatori non chiusi: ${stack.reversed.take(5).join(" ")} '
        '(possibile troncamento)',
      );
    }

    return issues;
  }

  static List<String> validateChanges(List<AiProposedFileChange> changes) {
    final errors = <String>[];
    for (final change in changes) {
      final fileIssues = validateFile(
        path: change.path,
        content: change.content,
      );
      if (fileIssues.isNotEmpty) {
        errors.add('${change.path}: ${fileIssues.join(", ")}');
      }
    }
    return errors;
  }
}
