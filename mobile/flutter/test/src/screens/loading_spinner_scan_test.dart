import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// A wait that shows a picture of what is coming draws a `Skeleton`, never a
/// spinner (owner, 6 Dec 2026: "anything that should have a skeleton
/// should"). A spinner stays only on a button or short action, a camera that
/// is starting, the boot restore and the dev scenario list. This scan fails
/// on any `CircularProgressIndicator` or `LoadingState` outside those files.
const _spinnerFiles = <String, String>{
  'core/ui/button.dart': 'button busy state',
  'core/ui/chat_composer.dart': 'send in flight',
  'core/ui/provider_auth_button.dart': 'sign-in button busy state',
  'core/ui/broadcast_parts.dart': 'broadcast starting',
  'core/ui/loading_state.dart': 'the Loading State part itself',
  'app/boot_screen.dart': 'session restore',
  'features/measurements/presentation/capture_screen.dart':
      'dev-only scenario list',
};

const _loadingStateFiles = <String, String>{
  'core/ui/loading_state.dart': 'the part itself',
  'features/reels/presentation/reel_record_screen.dart': 'camera starting',
  'features/stories/presentation/story_creator_screen.dart': 'camera starting',
  'features/profile/presentation/delete_confirm_screen.dart':
      'deleting is an action',
};

Map<String, String> _libSources() {
  final root = Directory('lib/src');
  expect(root.existsSync(), isTrue, reason: 'run from mobile/flutter');
  final sources = <String, String>{};
  for (final file in root.listSync(recursive: true)) {
    if (file is! File || !file.path.endsWith('.dart')) continue;
    if (file.path.endsWith('.g.dart') || file.path.endsWith('.freezed.dart')) {
      continue;
    }
    sources[file.path.substring('lib/src/'.length)] = file.readAsStringSync();
  }
  return sources;
}

void main() {
  final sources = _libSources();

  test('the scan reads the whole source tree', () {
    expect(sources.length, greaterThan(200));
  });

  test(
    'no screen draws a CircularProgressIndicator outside the allowed list',
    () {
      final offenders = <String>[
        for (final entry in sources.entries)
          if (entry.value.contains('CircularProgressIndicator(') &&
              !_spinnerFiles.containsKey(entry.key))
            entry.key,
      ];
      expect(
        offenders,
        isEmpty,
        reason: 'a loading branch draws a Skeleton, not a spinner',
      );
    },
  );

  test('every allowed spinner file still draws one', () {
    final stale = <String>[
      for (final path in _spinnerFiles.keys)
        if (!(sources[path]?.contains('CircularProgressIndicator(') ?? false))
          path,
    ];
    expect(stale, isEmpty, reason: 'remove it from the allowed list');
  });

  test('LoadingState is used only where a spinner is allowed', () {
    final offenders = <String>[
      for (final entry in sources.entries)
        if (entry.value.contains(RegExp(r'\bLoadingState\(')) &&
            !_loadingStateFiles.containsKey(entry.key))
          entry.key,
    ];
    expect(offenders, isEmpty);
  });

  test('every allowed LoadingState file still uses it', () {
    final stale = <String>[
      for (final path in _loadingStateFiles.keys)
        if (!RegExp(r'\bLoadingState\(').hasMatch(sources[path] ?? '')) path,
    ];
    expect(stale, isEmpty, reason: 'remove it from the allowed list');
  });
}
