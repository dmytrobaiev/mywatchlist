import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Triage governance & architectural guards', () {
    test('docs/triage_log.md entries include required fields', () {
      final logFile = File('docs/triage_log.md');
      expect(logFile.existsSync(), isTrue, reason: 'docs/triage_log.md must exist on triage');

      final content = logFile.readAsStringSync();
      final entryPattern = RegExp(r'^## \[TRIAGE-\d+\].*$', multiLine: true);
      final matches = entryPattern.allMatches(content).toList();
      expect(matches, isNotEmpty, reason: 'docs/triage_log.md must contain at least one TRIAGE entry');

      for (var i = 0; i < matches.length; i++) {
        final start = matches[i].start;
        final end = i + 1 < matches.length ? matches[i + 1].start : content.length;
        final section = content.substring(start, end);
        final header = matches[i].group(0)!;

        for (final requiredField in const [
          '- **Issue:**',
          '- **Reason:**',
          '- **Change:**',
          '- **Files touched:**',
          '- **Depends on:**',
        ]) {
          expect(
            section.contains(requiredField),
            isTrue,
            reason: '$header is missing required field "$requiredField"',
          );
        }
      }
    });

    test('newly consolidated lib/ui/features/ modules avoid direct SharedPreferences, print, and static singletons', () {
      final featuresDir = Directory('lib/ui/features');
      if (!featuresDir.existsSync()) return;

      final dartFiles = featuresDir
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => f.path.endsWith('.dart'))
          .toList();

      final violations = <String>[];
      final rawPrintRe = RegExp(r'(^|[^a-zA-Z0-9_])print\(');
      final singletonRe = RegExp(r'\.(instance|i)\b');

      for (final file in dartFiles) {
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i];
          final trimmed = line.trimLeft();
          if (trimmed.startsWith('//') || trimmed.startsWith('///')) continue;
          final loc = '${file.path}:${i + 1}';

          if (line.contains('SharedPreferences.getInstance')) {
            violations.add('$loc: direct SharedPreferences.getInstance() call');
          }
          if (rawPrintRe.hasMatch(line)) {
            violations.add('$loc: raw print() call');
          }
          if (singletonRe.hasMatch(line)) {
            violations.add('$loc: static singleton (.instance / .i) lookup');
          }
        }
      }

      expect(
        violations,
        isEmpty,
        reason: 'Architectural guard violations in lib/ui/features/:\n${violations.join('\n')}',
      );
    });
  });
}
