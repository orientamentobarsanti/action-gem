import 'package:flutter_test/flutter_test.dart';

import 'package:action_gem/features/ai_orchestrator/models/ai_fix_plan.dart';
import 'package:action_gem/features/github_repo/models/repo_models.dart';

void main() {
  group('CodeIntegrityValidator', () {
    test('accetta codice Dart valido con interpolazioni, raw string e commenti', () {
      const dartCode = '''
// parentesi nel commento ( { [
String greet(String name) {
  final pattern = r'^[a-z]+\$';
  final msg = 'Ciao \${name.toUpperCase()} (\$pattern)';
  return msg;
}
''';
      final issues = CodeIntegrityValidator.validateFile(
        path: 'lib/greet.dart',
        content: dartCode,
      );
      expect(issues, isEmpty);
    });

    test('rileva parentesi tonde o graffe sbilanciate', () {
      const broken = '''
void main() {
  print("ciao";
}
''';
      final issues = CodeIntegrityValidator.validateFile(
        path: 'lib/main.dart',
        content: broken,
      );
      expect(issues, isNotEmpty);
    });

    test('rileva stringa non chiusa (troncamento)', () {
      const truncated = '''
void main() {
  final s = "testo troncato
''';
      final issues = CodeIntegrityValidator.validateFile(
        path: 'lib/main.dart',
        content: truncated,
      );
      expect(issues, isNotEmpty);
    });

    test('rimuove fence Markdown esterni solo per file non-Markdown', () {
      const fenced = '```dart\nvoid main() {}\n```';
      expect(
        CodeIntegrityValidator.stripWrappingCodeFence(
          fenced,
          path: 'lib/main.dart',
        ),
        'void main() {}',
      );
      expect(
        CodeIntegrityValidator.stripWrappingCodeFence(
          fenced,
          path: 'README.md',
        ),
        fenced,
      );
    });

    test('valida JSON generato', () {
      expect(
        CodeIntegrityValidator.validateFile(
          path: 'repo_map.json',
          content: '{"ok": true}',
        ),
        isEmpty,
      );
      expect(
        CodeIntegrityValidator.validateFile(
          path: 'repo_map.json',
          content: '{"ok": ',
        ),
        isNotEmpty,
      );
    });
  });

  group('JsonPayloadExtractor', () {
    test('estrae oggetto JSON da testo misto con fence Markdown', () {
      const raw = 'Ecco il risultato:\n```json\n{"a": 1, "b": "ok"}\n```\nFatto.';
      final obj = JsonPayloadExtractor.parseObject(raw);
      expect(obj['a'], 1);
      expect(obj['b'], 'ok');
    });
  });

  group('WorkflowRunInfo', () {
    test('parsa stati in_progress, success e failure con html_url', () {
      final running = WorkflowRunInfo.fromJson({
        'id': 1,
        'name': 'CI',
        'status': 'in_progress',
        'conclusion': null,
        'head_branch': 'main',
        'html_url': 'https://github.com/org/repo/actions/runs/1',
        'run_number': 42,
      });
      expect(running.isInProgress, isTrue);
      expect(running.isSuccess, isFalse);
      expect(running.statusLabel, 'In esecuzione');

      final ok = WorkflowRunInfo.fromJson({
        'id': 2,
        'name': 'CI',
        'status': 'completed',
        'conclusion': 'success',
        'head_branch': 'main',
        'html_url': 'https://github.com/org/repo/actions/runs/2',
      });
      expect(ok.isSuccess, isTrue);
      expect(ok.statusLabel, 'Successo');

      final fail = WorkflowRunInfo.fromJson({
        'id': 3,
        'name': 'CI',
        'status': 'completed',
        'conclusion': 'failure',
        'head_branch': 'main',
        'html_url': 'https://github.com/org/repo/actions/runs/3',
      });
      expect(fail.isFailure, isTrue);
      expect(fail.statusLabel, 'Fallito');
    });
  });
}
