import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// No new English literal in a screen: copy lives in the ARB files. The
/// baseline holds the literals still to move; a file may only go down.
void main() {
  final pattern = RegExp(
    r'(?:Text\(|title: |label: |detail: |hintText: |heading: |message: |'
    r"semanticLabel: |tooltip: )'([A-Z][a-z][^'\\$]*)'",
  );

  test('no screen gains a hardcoded English string', () {
    final baseline =
        (jsonDecode(
                  File(
                    'test/src/core/l10n/hardcoded_copy_baseline.json',
                  ).readAsStringSync(),
                )
                as Map<String, dynamic>)
            .map((k, v) => MapEntry(k, v as int));
    var scanned = 0;
    final worse = <String>[];
    for (final entity in Directory('lib/src').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.contains('core/sample') ||
          entity.path.endsWith('.g.dart')) {
        continue;
      }
      scanned++;
      final n = pattern.allMatches(entity.readAsStringSync()).length;
      final allowed = baseline[entity.path] ?? 0;
      if (n > allowed) worse.add('${entity.path}: $n, allowed $allowed');
    }
    expect(scanned, greaterThan(300), reason: 'the sources were not read');
    expect(worse, isEmpty);
  });
}
