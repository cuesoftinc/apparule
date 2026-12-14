import 'package:apparule/src/app/app.dart';
import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/app/provider_retry.dart';
import 'package:apparule/src/core/telemetry/datadog_telemetry_service.dart';
import 'package:apparule/src/core/telemetry/telemetry_config.dart';
import 'package:apparule/src/core/telemetry/telemetry_service.dart';
import 'package:apparule/src/core/ui/share_origin.dart';
import 'package:apparule/src/core/utils/app_flavor.dart';
import 'package:apparule/src/core/video/reduced_data.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// Riverpod 3 trimmed flutter_riverpod's export surface — Override lives in
// the annotation package's re-exports.
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

/// Shared bootstrap (mobile-implementation.md §3): binds the flavor and the
/// entrypoint's override set into one ProviderScope and runs the app.
///
/// [firebaseOptions] is the §2 Firebase seam for push: an entrypoint passes
/// its flavor's `DefaultFirebaseOptions.currentPlatform` (from the
/// `flutterfire configure`-generated options file — `firebase_options
/// .dart` for prod, `firebase_options_dev.dart` for dev). Auth does not
/// use it (§9). No entrypoint passes it yet; generating the options
/// files is blocked on `firebase login --reauth`.
///
/// [telemetry] is the Datadog configuration; unset, it is read from the
/// `DD_CLIENT_TOKEN` and `DD_APPLICATION_ID` defines. When both are set the
/// app starts inside `DatadogSdk.runApp`, which reports Flutter and platform
/// errors and native crashes; otherwise nothing is sent.
Future<void> bootstrap({
  required AppFlavor flavor,
  List<Override> overrides = const <Override>[],
  FirebaseOptions? firebaseOptions,
  TelemetryConfig? telemetry,
}) async {
  final config = telemetry ?? TelemetryConfig.fromEnvironment(flavor);
  if (config.enabled) {
    await DatadogTelemetryService.runApp(
      config,
      (service) => _start(flavor, overrides, firebaseOptions, service),
    );
  } else {
    await _start(flavor, overrides, firebaseOptions, null);
  }
}

Future<void> _start(
  AppFlavor flavor,
  List<Override> overrides,
  FirebaseOptions? firebaseOptions,
  TelemetryService? telemetry,
) async {
  WidgetsFlutterBinding.ensureInitialized();
  recordShareTaps();
  // Low Power or Low Data Mode is known before the first video can autoplay.
  await ReducedData.prime();
  if (firebaseOptions != null) {
    await Firebase.initializeApp(options: firebaseOptions);
  }
  runApp(
    ProviderScope(
      retry: appProviderRetry,
      overrides: <Override>[
        appFlavorProvider.overrideWith((ref) => flavor),
        if (telemetry != null)
          telemetryServiceProvider.overrideWith((ref) => telemetry),
        ...overrides,
      ],
      child: const ApparuleApp(),
    ),
  );
}
