import 'dart:async';

import 'package:apparule/src/app/app.dart';
import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/app/provider_retry.dart';
import 'package:apparule/src/core/telemetry/datadog_telemetry_service.dart';
import 'package:apparule/src/core/telemetry/telemetry_config.dart';
import 'package:apparule/src/core/telemetry/telemetry_service.dart';
import 'package:apparule/src/core/ui/share_origin.dart';
import 'package:apparule/src/core/utils/app_flavor.dart';
import 'package:apparule/src/core/video/reduced_data.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' as widgets;
import 'package:flutter_riverpod/flutter_riverpod.dart';
// Riverpod 3 trimmed flutter_riverpod's export surface — Override lives in
// the annotation package's re-exports.
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

/// Shared bootstrap (mobile-implementation.md §3): binds the flavor and the
/// entrypoint's override set into one ProviderScope and runs the app.
///
/// Nothing slow runs before the first frame: the app is started at once and
/// every platform start-up (Datadog, the reduced-data read) runs beside it.
/// The native launch screen is therefore up only as long as the engine takes
/// to start; the branded splash ([ApparuleApp]'s boot gate) covers the rest.
///
/// [telemetry] is the Datadog configuration; unset, it is read from the
/// `DD_CLIENT_TOKEN` and `DD_APPLICATION_ID` defines. When both are set,
/// Flutter and platform errors are caught from the first frame (one raised
/// while the SDK is still starting is reported once it is up) and native
/// crashes once the SDK is up; otherwise nothing is sent.
Future<void> bootstrap({
  required AppFlavor flavor,
  List<Override> overrides = const <Override>[],
  TelemetryConfig? telemetry,
  @visibleForTesting BootHooks hooks = const BootHooks(),
}) async {
  widgets.WidgetsFlutterBinding.ensureInitialized();
  final config = telemetry ?? TelemetryConfig.fromEnvironment(flavor);
  final service = config.enabled ? hooks.startTelemetry(config) : null;
  recordShareTaps();
  // Read long before the first video: the boot splash holds for 720 ms.
  unawaited(hooks.primeReducedData());
  hooks.runApp(
    ProviderScope(
      retry: appProviderRetry,
      overrides: <Override>[
        appFlavorProvider.overrideWith((ref) => flavor),
        if (service != null)
          telemetryServiceProvider.overrideWith((ref) => service),
        ...overrides,
      ],
      child: const ApparuleApp(),
    ),
  );
}

/// The start-up work [bootstrap] runs; tests swap in fakes to prove the app
/// starts without waiting on any of it.
@immutable
class BootHooks {
  const BootHooks({
    this.startTelemetry = DatadogTelemetryService.start,
    this.primeReducedData = ReducedData.prime,
    this.runApp = widgets.runApp,
  });

  /// Starts telemetry and returns its service without waiting for the SDK.
  final TelemetryService Function(TelemetryConfig config) startTelemetry;

  /// Reads Low Power or Low Data Mode before the first video can autoplay.
  final Future<void> Function() primeReducedData;

  final void Function(widgets.Widget app) runApp;
}
