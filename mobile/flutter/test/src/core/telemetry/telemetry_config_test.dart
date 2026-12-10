import 'package:apparule/src/core/telemetry/redact.dart';
import 'package:apparule/src/core/telemetry/telemetry_config.dart';
import 'package:apparule/src/core/utils/app_flavor.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TelemetryConfig', () {
    test(
      'dev reports as staging and prod as production, never development',
      () {
        expect(TelemetryConfig.envOf(AppFlavor.dev), 'staging');
        expect(TelemetryConfig.envOf(AppFlavor.prod), 'production');
      },
    );

    test(
      'is off until both the client token and the application id are set',
      () {
        expect(const TelemetryConfig(env: 'staging').enabled, isFalse);
        expect(
          const TelemetryConfig(env: 'staging', clientToken: 't').enabled,
          isFalse,
        );
        expect(
          const TelemetryConfig(env: 'staging', applicationId: 'a').enabled,
          isFalse,
        );
        expect(
          const TelemetryConfig(
            env: 'staging',
            clientToken: 't',
            applicationId: 'a',
          ).enabled,
          isTrue,
        );
      },
    );

    test('with no defines in a test run the app reads as off', () {
      expect(TelemetryConfig.fromEnvironment(AppFlavor.prod).enabled, isFalse);
    });

    test('the API host is the one first-party host', () {
      expect(
        const TelemetryConfig(
          env: 'production',
          apiUrl: 'https://api.apparule.com',
        ).firstPartyHosts,
        <String>['api.apparule.com'],
      );
      expect(const TelemetryConfig(env: 'production').firstPartyHosts, isEmpty);
      expect(
        const TelemetryConfig(
          env: 'production',
          apiUrl: 'not a url',
        ).firstPartyHosts,
        isEmpty,
      );
    });
  });

  group('redactTokenQuery', () {
    test('replaces a token value and keeps the other parameters', () {
      expect(
        redactTokenQuery('https://x.test/track?order=7&token=abc123'),
        'https://x.test/track?order=7&token=redacted',
      );
      expect(
        redactTokenQuery('https://x.test/a?Token=abc&b=1'),
        'https://x.test/a?Token=redacted&b=1',
      );
    });

    test('leaves a URL with no query or no token unchanged', () {
      expect(redactTokenQuery('https://x.test/a'), 'https://x.test/a');
      expect(redactTokenQuery('https://x.test/a?b=1'), 'https://x.test/a?b=1');
    });
  });
}
