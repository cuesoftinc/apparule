import 'dart:async';

import 'package:apparule/src/core/telemetry/redact.dart';
import 'package:apparule/src/core/telemetry/telemetry_config.dart';
import 'package:apparule/src/core/telemetry/telemetry_service.dart';
import 'package:datadog_dio/datadog_dio.dart';
import 'package:datadog_flutter_plugin/datadog_flutter_plugin.dart';
import 'package:datadog_flutter_plugin/datadog_internal.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// Starts the SDK with [configuration]; completes once it reports.
typedef DatadogInitializer =
    Future<void> Function(DatadogSdk sdk, DatadogConfiguration configuration);

/// The Datadog SDK's side of [TelemetryService]. RUM is operational
/// telemetry, so tracking consent is granted at start; no replay, no user
/// text, only the account id.
///
/// The SDK starts beside the first frame, never before it
/// ([DatadogTelemetryService.start]): errors raised meanwhile are held and
/// reported once it is up, and API calls and the account wait for it (at
/// most [readyWait]), so nothing it saw before is lost.
class DatadogTelemetryService implements TelemetryService {
  DatadogTelemetryService(this._sdk, {Future<void>? ready})
    : _ready = _bounded(ready ?? Future<void>.value());

  /// Hooks Flutter and platform errors, starts the SDK without waiting for it
  /// and returns the service at once, so the app draws its first frame while
  /// the SDK starts (what `DatadogSdk.runApp` does, minus the wait). Errors
  /// raised before the SDK is up are reported when it is.
  factory DatadogTelemetryService.start(
    TelemetryConfig config, {
    DatadogInitializer initialize = initializeSdk,
  }) {
    WidgetsFlutterBinding.ensureInitialized();
    final sdk = DatadogSdk.instance;
    final relay = StartupErrorRelay(
      flutterError: (details) => sdk.rum?.handleFlutterError(details),
      platformError: (error, stack) => sdk.rum?.addErrorInfo(
        error.toString(),
        RumErrorSource.source,
        stackTrace: stack,
      ),
    )..install();
    final ready = _guarded(
      () => initialize(sdk, configurationOf(config)),
    ).whenComplete(relay.open);
    return DatadogTelemetryService(sdk, ready: ready);
  }

  /// The longest an API call or the account waits for the SDK to start; past
  /// it they go on without it.
  static const Duration readyWait = Duration(seconds: 2);

  final DatadogSdk _sdk;
  final Future<void> _ready;
  late final DatadogNavigationObserver _observer = DatadogNavigationObserver(
    datadogSdk: _sdk,
  );

  /// The SDK configuration: service `apparule-mobile`, the flavor's
  /// environment, every session sampled, native crashes on, the API as the
  /// one first-party host, and a `token` query value never leaving the phone.
  static DatadogConfiguration configurationOf(TelemetryConfig config) =>
      DatadogConfiguration(
        clientToken: config.clientToken,
        env: config.env,
        site: DatadogSite.us1,
        service: kTelemetryService,
        nativeCrashReportEnabled: true,
        firstPartyHosts: config.firstPartyHosts,
        rumConfiguration: DatadogRumConfiguration(
          applicationId: config.applicationId,
          resourceEventMapper: (event) {
            event.resource.url = redactTokenQuery(event.resource.url);
            return event;
          },
        ),
      );

  /// The SDK's own start, as `DatadogSdk.runApp` runs it.
  static Future<void> initializeSdk(
    DatadogSdk sdk,
    DatadogConfiguration configuration,
  ) async {
    await sdk.initialize(configuration, TrackingConsent.granted);
    sdk.updateConfigurationInfo(LateConfigurationProperty.trackErrors, true);
  }

  /// A start that fails leaves telemetry off; it never takes the app down.
  static Future<void> _guarded(Future<void> Function() initialize) async {
    try {
      await initialize();
    } on Object catch (error) {
      debugPrint('Datadog did not start: $error');
    }
  }

  static Future<void> _bounded(Future<void> ready) =>
      ready.timeout(readyWait, onTimeout: () {}).catchError((Object _) {});

  @override
  bool get isActive => true;

  @override
  NavigatorObserver? get navigatorObserver => _observer;

  @override
  void instrumentHttp(Dio dio) => dio.interceptors
    ..add(TelemetryReadyInterceptor(_ready))
    ..add(DatadogDioInterceptor(datadogSdk: _sdk));

  @override
  void setAccount(String? accountId) => unawaited(
    _ready.then((_) {
      if (accountId == null || accountId.isEmpty) {
        _sdk.clearUserInfo();
      } else {
        _sdk.setUserInfo(id: accountId);
      }
    }),
  );
}

/// Holds each API call until telemetry is ready (a bounded wait), so the
/// first calls of a cold start are still recorded and carry trace headers.
class TelemetryReadyInterceptor extends Interceptor {
  TelemetryReadyInterceptor(this._ready);

  final Future<void> _ready;

  @override
  Future<void> onRequest(
    RequestOptions options,
    RequestInterceptorHandler handler,
  ) async {
    await _ready;
    handler.next(options);
  }
}

/// Keeps Flutter and platform errors raised before the SDK is up and hands
/// them over once it is ([open]); from then on each goes straight through.
/// The handlers installed before it still see every error at once.
class StartupErrorRelay {
  StartupErrorRelay({
    required this.flutterError,
    required this.platformError,
    this.capacity = 50,
  });

  final void Function(FlutterErrorDetails details) flutterError;
  final void Function(Object error, StackTrace stack) platformError;

  /// The most errors kept while waiting; later ones are dropped.
  final int capacity;

  List<void Function()>? _held = <void Function()>[];

  /// Whether errors now go straight to the SDK.
  bool get isOpen => _held == null;

  /// Becomes `FlutterError.onError` and `PlatformDispatcher.onError`, each
  /// calling the handler it replaces.
  void install() {
    final previousFlutter = FlutterError.onError;
    FlutterError.onError = (details) {
      addFlutterError(details);
      previousFlutter?.call(details);
    };
    final dispatcher = PlatformDispatcher.instance;
    final previousPlatform = dispatcher.onError;
    dispatcher.onError = (error, stack) {
      addPlatformError(error, stack);
      return previousPlatform?.call(error, stack) ?? false;
    };
  }

  void addFlutterError(FlutterErrorDetails details) =>
      _deliver(() => flutterError(details));

  void addPlatformError(Object error, StackTrace stack) =>
      _deliver(() => platformError(error, stack));

  /// Reports what was held, in order, and lets every later error through.
  void open() {
    final held = _held;
    _held = null;
    held?.forEach((send) => send());
  }

  void _deliver(void Function() send) {
    final held = _held;
    if (held == null) {
      send();
    } else if (held.length < capacity) {
      held.add(send);
    }
  }
}
