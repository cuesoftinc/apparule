import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Display copy follows Figma file A: curly apostrophes everywhere, and the
/// legal links read "Privacy policy" and "Terms of service".
const _settingsRows = <String>{'helpTermsRow', 'helpPrivacyRow'};

void main() {
  final arb = jsonDecode(File('lib/l10n/app_en.arb').readAsStringSync());
  final copy = <String, String>{
    for (final entry in (arb as Map<String, dynamic>).entries)
      if (!entry.key.startsWith('@') && entry.value is String)
        entry.key: entry.value as String,
  };

  test('the ARB holds no straight apostrophe in display copy', () {
    expect(copy.length, greaterThan(100), reason: 'the ARB was not read');
    final offenders = <String>[
      for (final entry in copy.entries)
        if (entry.value.contains("'")) '${entry.key}: ${entry.value}',
    ];
    expect(offenders, isEmpty);
  });

  test(
    'Dart sources hold no straight apostrophe in a double-quoted string',
    () {
      final straight = RegExp(r'''"[^"\n]*[A-Za-z]'[A-Za-z][^"\n]*"''');
      final offenders = <String>[];
      var scanned = 0;
      for (final file in Directory('lib/src').listSync(recursive: true)) {
        if (file is! File || !file.path.endsWith('.dart')) continue;
        scanned++;
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i].trimLeft();
          if (line.startsWith('//')) continue;
          if (straight.hasMatch(line)) {
            offenders.add('${file.path}:${i + 1}: $line');
          }
        }
      }
      expect(scanned, greaterThan(100), reason: 'no Dart sources were read');
      expect(offenders, isEmpty);
    },
  );

  test('the legal links read Privacy policy and Terms of service', () {
    expect(copy['signInLegalPrivacy'], 'Privacy policy');
    expect(copy['signInLegalTerms'], 'Terms of service');
    final offenders = <String>[
      for (final entry in copy.entries)
        // The Settings rows are interface chrome, in Title Case.
        if (!_settingsRows.contains(entry.key) &&
            RegExp('Privacy Policy|Terms of Service').hasMatch(entry.value))
          '${entry.key}: ${entry.value}',
    ];
    expect(offenders, isEmpty);
  });
}
