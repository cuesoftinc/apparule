import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A raw `SnackBar` with an action never leaves the screen (Flutter keeps
/// it until it is dismissed), and a plain one is a full-width stripe where
/// the design draws a floating pill (owner, 6 Dec 2026: "Does this stripe
/// never auto disappear after a while"). Every toast goes through
/// `showAppToast`, so this scan fails on any `SnackBar(`, `SnackBarAction(`
/// or `showSnackBar(` outside the file that draws the toast.
const _toastFile = 'core/ui/toast.dart';

Map<String, String> _libSources() {
  final sources = <String, String>{};
  for (final file in Directory('lib/src').listSync(recursive: true)) {
    if (file is! File || !file.path.endsWith('.dart')) continue;
    if (file.path.endsWith('.g.dart') || file.path.endsWith('.freezed.dart')) {
      continue;
    }
    sources[file.path.substring('lib/src/'.length)] = file.readAsStringSync();
  }
  return sources;
}

void main() {
  late final Map<String, String> sources;

  setUpAll(() => sources = _libSources());

  test('the scan reads the whole source tree and the toast file', () {
    expect(sources.length, greaterThan(200));
    expect(sources[_toastFile], contains('SnackBar('));
  });

  test('no screen builds a raw SnackBar outside the toast file', () {
    final offenders = <String>[
      for (final entry in sources.entries)
        if (entry.key != _toastFile &&
            RegExp(
              r'\bSnackBar(Action)?\(|\.showSnackBar\(',
            ).hasMatch(entry.value))
          entry.key,
    ];
    expect(
      offenders,
      isEmpty,
      reason: 'use showAppToast / showAppToastOn from core/ui/toast.dart',
    );
  });

  test('the toast file never passes an action to the SnackBar', () {
    expect(sources[_toastFile], isNot(contains('action:')));
  });
}
