import 'dart:async';
import 'dart:io';

import 'package:apparule/src/app/app.dart';
import 'package:apparule/src/app/boot_screen.dart';
import 'package:apparule/src/app/bootstrap.dart';
import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/telemetry/telemetry_config.dart';
import 'package:apparule/src/core/telemetry/telemetry_service.dart';
import 'package:apparule/src/core/utils/app_flavor.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/in_memory_persistence.dart';

/// N248: a cold start draws its first frame without waiting on any platform
/// start-up. Telemetry and the reduced-data read here never finish, and the
/// app still starts and shows its splash.
void main() {
  testWidgets('the app starts while telemetry and reduced data never finish', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final neverPrimed = Completer<void>();
    TelemetryConfig? started;
    Widget? app;
    await bootstrap(
      flavor: AppFlavor.dev,
      overrides: fakeRepositoryOverrides(
        persistenceService: InMemoryPersistenceService(),
      ),
      telemetry: const TelemetryConfig(
        env: 'staging',
        clientToken: 'pub-token',
        applicationId: 'app-id',
      ),
      hooks: BootHooks(
        startTelemetry: (config) {
          started = config;
          return const _StartingTelemetry();
        },
        primeReducedData: () => neverPrimed.future,
        runApp: (widget) => app = widget,
      ),
    ).timeout(const Duration(seconds: 1));

    expect(started?.enabled, isTrue);
    expect(app, isA<ProviderScope>());
    await tester.pumpWidget(app!);
    expect(find.byType(ApparuleApp), findsOneWidget);
    expect(find.byType(BootScreen), findsOneWidget);
    expect(neverPrimed.isCompleted, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  test('bootstrap awaits nothing before runApp', () {
    final source = File('lib/src/app/bootstrap.dart').readAsStringSync();
    final body = source.substring(
      source.indexOf('Future<void> bootstrap('),
      source.indexOf('class BootHooks'),
    );
    expect(
      RegExp(r'\bawait\b').hasMatch(body),
      isFalse,
      reason:
          'Start slow work unawaited beside the first frame (N248); '
          'never await it before runApp.',
    );
  });
}

/// A telemetry service whose SDK is still starting: it records nothing.
class _StartingTelemetry extends TelemetryServiceOff {
  const _StartingTelemetry();

  @override
  bool get isActive => true;
}
