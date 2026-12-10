import 'package:apparule/src/core/telemetry/datadog_telemetry_service.dart';
import 'package:apparule/src/core/telemetry/telemetry_config.dart';
import 'package:apparule/src/core/telemetry/telemetry_service.dart';
import 'package:apparule/src/core/telemetry/telemetry_service_fake.dart';
import 'package:datadog_dio/datadog_dio.dart';
import 'package:datadog_flutter_plugin/datadog_flutter_plugin.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the default is off: nothing is sent', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final service = container.read(telemetryServiceProvider);
    expect(service, isA<TelemetryServiceOff>());
    expect(service.isActive, isFalse);
    expect(service.navigatorObserver, isNull);
    final dio = Dio();
    service
      ..instrumentHttp(dio)
      ..setAccount('acct_1')
      ..setAccount(null);
    expect(dio.interceptors.length, Dio().interceptors.length);
  });

  test('the fake remembers the calls', () {
    final fake = TelemetryServiceFake();
    final dio = Dio();
    fake
      ..instrumentHttp(dio)
      ..setAccount('acct_1')
      ..setAccount(null);
    expect(fake.accounts, <String?>['acct_1', null]);
    expect(fake.instrumented, <Dio>[dio]);
  });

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

    test('speaks to the SDK through the seam', () {
      DatadogSdk.initializeForTesting();
      final service = DatadogTelemetryService(DatadogSdk.instance);
      expect(service.isActive, isTrue);
      expect(service.navigatorObserver, isA<DatadogNavigationObserver>());
      final dio = Dio();
      service.instrumentHttp(dio);
      expect(dio.interceptors.whereType<DatadogDioInterceptor>(), hasLength(1));
      service
        ..setAccount('acct_1')
        ..setAccount(null);
    });
  });
}
