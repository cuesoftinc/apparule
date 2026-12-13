import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Loading is a skeleton in the loaded layout, never a spinner. The only
/// spinner is the system pull-to-refresh, so these files alone may draw one.
const Set<String> _allowed = <String>{
  'core/ui/gradient_refresh_spinner.dart',
  'core/paging/app_refresh_scroll_view.dart',
  'core/paging/tick_spinner.dart',
};

final RegExp _spinner = RegExp(
  'CircularProgressIndicator|'
  'CupertinoActivityIndicator|RefreshProgressIndicator|'
  r'GradientSpinnerIndicator|\bRingSpinner\b|\bTickSpinner\b|'
  r'\bAppSpinner\b|\bLoadingState\(',
);

void main() {
  test('no spinner outside the pull-to-refresh control', () {
    final root = Directory('lib/src');
    final files = root
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart') && !f.path.endsWith('.g.dart'))
        .toList();
    expect(files, isNotEmpty);
    final found = <String>[];
    for (final file in files) {
      final rel = file.path.substring('lib/src/'.length);
      if (_allowed.contains(rel)) continue;
      final lines = file.readAsLinesSync();
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i].trimLeft();
        if (line.startsWith('//') || line.startsWith('///')) continue;
        if (_spinner.hasMatch(line)) found.add('$rel:${i + 1}');
      }
    }
    expect(found, isEmpty, reason: 'in-content spinner: use a skeleton');
  });
}
