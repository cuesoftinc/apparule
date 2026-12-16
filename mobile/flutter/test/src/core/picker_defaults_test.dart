import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Build check: no country, currency, bank or dial-code picker may start on
/// its first item. A choice nobody made stays empty (the field shows its
/// hint, the form will not submit, the API refuses a missing country). Two
/// production designer profiles saved Afghanistan and Albania, the first two
/// countries by name, because nobody had chosen one.
void main() {
  // A first-item read of a list that names countries, currencies or banks.
  final firstItem = RegExp(
    r'\w*(countr|currenc|bank|dial)\w*\s*(\?|!)?\.(first|firstOrNull)\b'
    r'|\w*(countr|currenc|bank|dial)\w*\s*\[0\]',
    caseSensitive: false,
  );

  // File: why a first item is right there. Keep this short.
  const allowed = <String, String>{
    // The Discover price filter starts on the viewer's own currency (the list
    // puts it first); it narrows a search and is never saved to the account.
    'features/feed/presentation/explore_filter_sheet.dart': 'viewer currency',
    // Wording for an error message only; nothing is selected or sent.
    'features/wholesale/presentation/wholesale_screen.dart': 'error copy',
    // The fake API's sample advertiser: test data, not a picker.
    'features/ads/data/ads_repository_fake.dart': 'fake data',
  };

  test(
    'no picker starts on its first country, currency, bank or dial code',
    () {
      final lib = Directory('lib/src');
      final offenders = <String>[];
      for (final file in lib.listSync(recursive: true).whereType<File>()) {
        if (!file.path.endsWith('.dart') ||
            file.path.endsWith('.g.dart') ||
            file.path.endsWith('.freezed.dart')) {
          continue;
        }
        final rel = file.path.substring('lib/src/'.length);
        if (allowed.containsKey(rel)) continue;
        final lines = file.readAsLinesSync();
        for (var i = 0; i < lines.length; i++) {
          final line = lines[i].trim();
          if (line.startsWith('//') || line.startsWith('///')) continue;
          if (firstItem.hasMatch(line)) offenders.add('$rel:${i + 1}  $line');
        }
      }
      expect(offenders, isEmpty, reason: offenders.join('\n'));
    },
  );
}
