import 'dart:io';

import 'package:apparule/src/app/provider_retry.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// A failed load shows its designed state at once; Riverpod's default of ten
/// backed-off retries held the Profile skeleton on screen for over ten
/// seconds when the followers call failed.
void main() {
  test('the policy never retries', () {
    for (var count = 0; count < 12; count++) {
      expect(appProviderRetry(count, Exception('404')), isNull);
    }
  });

  test('a failing provider reaches its error state on the first build', () {
    final failing = FutureProvider<int>((ref) => throw Exception('404'));
    final container = ProviderContainer(retry: appProviderRetry);
    addTearDown(container.dispose);
    container.listen(failing, (_, _) {}, fireImmediately: true);

    expect(container.read(failing), isA<AsyncError<int>>());
    expect(container.read(failing).error, isA<Exception>());
  });

  test('the booted app and every test pump use the policy', () {
    final sources = <String>[
      'lib/src/app/bootstrap.dart',
      'test/helpers/boot_app.dart',
      'test/helpers/pump_app.dart',
      'test/helpers/pump_fit_screen.dart',
    ];
    for (final path in sources) {
      expect(
        File(path).readAsStringSync(),
        contains('retry: appProviderRetry'),
        reason: path,
      );
    }
  });
}
