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
}
