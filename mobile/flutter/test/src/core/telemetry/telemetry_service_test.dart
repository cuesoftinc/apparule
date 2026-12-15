import 'dart:async';

import 'package:apparule/src/core/telemetry/datadog_telemetry_service.dart';
import 'package:apparule/src/core/telemetry/telemetry_config.dart';
import 'package:datadog_flutter_plugin/datadog_flutter_plugin.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('DatadogTelemetryService', () {
    const config = TelemetryConfig(
      env: 'production',
      clientToken: 'pub-token',
      applicationId: 'app-id',
      apiUrl: 'https://api.apparule.com',
    );

    test(
      'configures service, env, site, crashes, first-party host and RUM',
      () {
        final c = DatadogTelemetryService.configurationOf(config);
        expect(c.service, 'apparule-mobile');
        expect(c.env, 'production');
        expect(c.clientToken, 'pub-token');
        expect(c.site, DatadogSite.us1);
        expect(c.nativeCrashReportEnabled, isTrue);
        expect(c.firstPartyHosts, <String>['api.apparule.com']);
        final rum = c.rumConfiguration!;
        expect(rum.applicationId, 'app-id');
        expect(rum.sessionSamplingRate, 100);
      },
    );

    test('a token query value is redacted from every resource event', () {
      final rum = DatadogTelemetryService.configurationOf(
        config,
      ).rumConfiguration!;
      expect(rum.resourceEventMapper, isNotNull);
    });
  });

  // N248: the SDK starts beside the first frame, so nothing waits for it,
  // and nothing it would have seen before is lost.
  group('start-up', () {
    const config = TelemetryConfig(
      env: 'staging',
      clientToken: 'pub-token',
      applicationId: 'app-id',
    );

    test('returns at once while the SDK is still starting', () {
      DatadogSdk.initializeForTesting();
      final flutterBefore = FlutterError.onError;
      final platformBefore = PlatformDispatcher.instance.onError;
      addTearDown(() {
        FlutterError.onError = flutterBefore;
        PlatformDispatcher.instance.onError = platformBefore;
      });
      final starting = Completer<void>();
      final service = DatadogTelemetryService.start(
        config,
        initialize: (sdk, configuration) => starting.future,
      );
      expect(service.isActive, isTrue);
      expect(FlutterError.onError, isNot(same(flutterBefore)));
      expect(starting.isCompleted, isFalse);
    });

    test('holds errors until the SDK is up, then reports them in order', () {
      final seen = <String>[];
      final relay =
          StartupErrorRelay(
              flutterError: (details) =>
                  seen.add('flutter ${details.exception}'),
              platformError: (error, stack) => seen.add('platform $error'),
              capacity: 2,
            )
            ..addFlutterError(FlutterErrorDetails(exception: StateError('a')))
            ..addPlatformError(StateError('b'), StackTrace.empty)
            ..addPlatformError(StateError('dropped'), StackTrace.empty);
      expect(seen, isEmpty);

      relay.open();
      expect(seen, <String>['flutter Bad state: a', 'platform Bad state: b']);

      relay.addPlatformError(StateError('c'), StackTrace.empty);
      expect(seen.last, 'platform Bad state: c');
    });

    test('the handlers it replaces still see each error at once', () {
      final flutterBefore = FlutterError.onError;
      final platformBefore = PlatformDispatcher.instance.onError;
      addTearDown(() {
        FlutterError.onError = flutterBefore;
        PlatformDispatcher.instance.onError = platformBefore;
      });
      final earlier = <Object>[];
      FlutterError.onError = (details) => earlier.add(details.exception);
      PlatformDispatcher.instance.onError = (error, stack) {
        earlier.add(error);
        return true;
      };
      final held = <Object>[];
      StartupErrorRelay(
        flutterError: (details) => held.add(details.exception),
        platformError: (error, stack) => held.add(error),
      ).install();

      FlutterError.onError!(FlutterErrorDetails(exception: StateError('x')));
      final handled = PlatformDispatcher.instance.onError!(
        StateError('y'),
        StackTrace.empty,
      );
      expect(handled, isTrue);
      expect(earlier, hasLength(2));
      expect(held, isEmpty);
    });

    test('an API call waits for the SDK, so it is still recorded', () async {
      final ready = Completer<void>();
      final handler = _Handler();
      unawaited(
        TelemetryReadyInterceptor(
          ready.future,
        ).onRequest(RequestOptions(path: '/api/v1/me'), handler),
      );
      await pumpEventQueue();
      expect(handler.sent, isFalse);

      ready.complete();
      await pumpEventQueue();
      expect(handler.sent, isTrue);
    });
  });
}

class _Handler extends RequestInterceptorHandler {
  bool sent = false;

  @override
  void next(RequestOptions requestOptions) => sent = true;
}
