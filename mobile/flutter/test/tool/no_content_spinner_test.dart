import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Loading is a skeleton in the loaded layout, never a spinner. The only
/// spinners: the system pull-to-refresh and a pressed button's own pending
/// state, so these files alone may draw one.
const Set<String> _allowed = <String>{
  'core/ui/progress.dart',
  'core/ui/button.dart',
  'core/ui/provider_auth_button.dart',
  'core/ui/google_auth_button.dart',
  'core/ui/gradient_refresh_spinner.dart',
  'core/paging/app_refresh_scroll_view.dart',
};

final RegExp _spinner = RegExp(
  r'CircularProgressIndicator|'
  r'CupertinoActivityIndicator|RefreshProgressIndicator|'
  r'\bAppSpinner\b|\bLoadingState\(',
);

void main() {
  test('no spinner outside the refresh control and button pending states', () {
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
