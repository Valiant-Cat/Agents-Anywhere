import 'package:agents_anywhere_mobile/core/workspace_path.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('workspaceComparisonKey', () {
    test('normalizes POSIX paths and removes dot segments', () {
      expect(
        workspaceComparisonKey('/Users/liam/Project/./src/..'),
        '/Users/liam/Project',
      );
      expect(workspaceComparisonKey('//share/folder/'), '//share/folder');
      expect(workspaceComparisonKey('relative/path'), isNull);
    });

    test('matches Windows paths case-insensitively', () {
      expect(
        workspaceComparisonKey(r'C:\Work\Project\', deviceOS: 'windows'),
        'c:/work/project',
      );
      expect(
        workspaceComparisonKey(r'\\Server\Share\Project'),
        '//server/share/project',
      );
      expect(workspaceComparisonKey(r'C:\', deviceOS: 'windows'), 'c:/');
      expect(workspaceComparisonKey(r'\\Server'), isNull);
    });
  });

  group('WorkspaceFileReference', () {
    test('parses line and column suffixes in both supported forms', () {
      final colon = WorkspaceFileReference.parse('lib/main.dart:12:4');
      expect(colon.path, 'lib/main.dart');
      expect(colon.line, 12);
      expect(colon.column, 4);

      final hash = WorkspaceFileReference.parse(r'C:\work\main.dart#L7C2');
      expect(hash.path, r'C:\work\main.dart');
      expect(hash.line, 7);
      expect(hash.column, 2);
    });

    test('decodes workspace file preview links', () {
      final reference = WorkspaceFileReference.fromLink(
        Uri.parse(
          'aa-workspace-file://preview?path=%2Ftmp%2Fmain.dart&line=9&column=2',
        ),
      );
      expect(reference.path, '/tmp/main.dart');
      expect(reference.line, 9);
      expect(reference.column, 2);
      expect(reference.pathWithLocation, '/tmp/main.dart:9:2');
    });

    test('rejects commands, URLs, and whitespace-only inline snippets', () {
      expect(WorkspaceFileReference.inline('git status'), isNull);
      expect(
        WorkspaceFileReference.inline('https://example.com/a.dart'),
        isNull,
      );
      expect(WorkspaceFileReference.inline('README.md'), isNotNull);
      expect(WorkspaceFileReference.inline('lib/main.dart:4'), isNotNull);
    });
  });

  test('linkifyWorkspaceInlineCode keeps fenced code unchanged', () {
    const source = '''
`lib/main.dart:12`

```text
`lib/ignored.dart`
```
''';
    final output = linkifyWorkspaceInlineCode(source);
    expect(
      output,
      contains(
        '[`lib/main.dart:12`](aa-workspace-file://preview?path=lib%2Fmain.dart&line=12)',
      ),
    );
    expect(output, contains('`lib/ignored.dart`'));
  });
}
