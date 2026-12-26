import 'package:flutter_test/flutter_test.dart';

import 'package:action_gem/core/errors/app_exception.dart';
import 'package:action_gem/features/github_repo/data/descriptor_parser.dart';

void main() {
  test('parsa descrittore JSON con ruolo, feature ed export', () {
    const rawJson = '''
{
  "project": "action_gem",
  "summary": "Orchestratore GitHub + AI",
  "files": {
    "lib/main.dart": {
      "role": "Entry point Flutter",
      "features": ["bootstrap"],
      "exports": ["main"]
    },
    "lib/app.dart": "Shell adattiva"
  }
}
''';

    final desc = DescriptorParser.parse(
      path: 'repo_map.json',
      rawContent: rawJson,
    );

    expect(desc.projectName, 'action_gem');
    expect(desc.files.length, 2);
    expect(desc.files['lib/main.dart']?.features, ['bootstrap']);
    expect(desc.files['lib/app.dart']?.role, 'Shell adattiva');
  });

  test('lancia AppException parsing su descrittore vuoto', () {
    expect(
      () => DescriptorParser.parse(path: 'repo_map.json', rawContent: '   '),
      throwsA(
        isA<AppException>().having(
          (e) => e.code,
          'code',
          'EMPTY_DESCRIPTOR',
        ),
      ),
    );
  });
}
