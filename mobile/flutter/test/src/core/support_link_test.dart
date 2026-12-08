import 'dart:io';

import 'package:apparule/src/core/support_link.dart';
import 'package:flutter_test/flutter_test.dart';

/// One support destination: every support or contact address in lib/ is
/// kSupportUrl, the web's support page (web/src/lib/support.test.ts).
void main() {
  test('kSupportUrl is the support page on the live host', () {
    expect(kSupportUrl, 'https://apparule.cuesoft.io/support');
  });

  test('lib/ names no other support or contact address', () {
    final pattern = RegExp(
      r'''["']((?:https?://|/)[^"'\s]*(?:support|contact|clients\.cuesoft\.io)[^"'\s]*)["']''',
    );
    final stray = <String>[];
    var read = 0;
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      if (file.path.endsWith('.g.dart') || file.path.contains('/generated/')) {
        continue;
      }
      read++;
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        for (final match in pattern.allMatches(lines[i])) {
          final link = match.group(1)!;
          if (link != kSupportUrl) stray.add('${file.path}:${i + 1} $link');
        }
      }
    }
    expect(read, greaterThan(300), reason: 'dart files read');
    expect(stray, isEmpty);
  });

  test('every privacy and terms link is the Apparule page', () {
    expect(kPrivacyUrl, 'https://privacy.cuesoft.io/apparule/');
    expect(kTermsUrl, 'https://terms.cuesoft.io/apparule/');
    final pattern = RegExp(
      r'''https?://(?:privacy|terms)\.cuesoft\.io[^"'\s]*''',
    );
    final stray = <String>[];
    var read = 0;
    for (final file in Directory('lib').listSync(recursive: true)) {
      if (file is! File || !file.path.endsWith('.dart')) continue;
      if (file.path.endsWith('.g.dart') || file.path.contains('/generated/')) {
        continue;
      }
      read++;
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        for (final match in pattern.allMatches(lines[i])) {
          final link = match.group(0)!;
          if (link != kPrivacyUrl && link != kTermsUrl) {
            stray.add('${file.path}:${i + 1} $link');
          }
        }
      }
    }
    expect(read, greaterThan(300), reason: 'dart files read');
    expect(stray, isEmpty);
  });
}
