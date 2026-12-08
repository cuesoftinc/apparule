import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// Widget and golden tests have no secure-storage plugin, so each test
/// root's in-memory stand-in must override every PersistenceService method
/// that reaches the keystore; one left out throws MissingPluginException
/// in whichever screen reads it.
void main() {
  final source = File(
    'lib/src/core/data/persistence_service.dart',
  ).readAsStringSync();
  // Each member starts on a line indented by two spaces; its name is the
  // first identifier that follows the return type's closing bracket.
  final starts = RegExp(
    '^  Future<',
    multiLine: true,
  ).allMatches(source).map((m) => m.start).toList();
  final name = RegExp(r'>\s*(\w+)\(');
  final keystore = <String>[
    for (var i = 0; i < starts.length; i++)
      if (source
          .substring(
            starts[i],
            i + 1 < starts.length ? starts[i + 1] : source.length,
          )
          .contains('_secureStorage.'))
        name.firstMatch(source.substring(starts[i]))!.group(1)!,
  ];

  test('the scan reads the keystore methods', () {
    expect(
      keystore,
      containsAll(<String>['readSessionToken', 'readCaptureDraft']),
    );
    expect(keystore.length, greaterThanOrEqualTo(6));
  });

  for (final helper in <String>[
    'test/helpers/in_memory_persistence.dart',
    'test_goldens/helpers/in_memory_persistence.dart',
  ]) {
    test('$helper overrides every keystore method', () {
      final text = File(helper).readAsStringSync();
      final missing = <String>[
        for (final name in keystore)
          if (!RegExp('\\b$name\\(').hasMatch(text)) name,
      ];
      expect(missing, isEmpty, reason: '$helper leaves these on the keystore');
    });
  }
}
