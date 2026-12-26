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
  });

  group('redactTokenQuery', () {
    test('hides X-Goog-Signature and X-Goog-Credential of a storage link', () {
      final out = redactTokenQuery(
        'https://storage.googleapis.com/b/o.jpg?X-Goog-Algorithm=GOOG4-RSA-SHA256'
        '&X-Goog-Credential=sa%40p.iam%2F20261226&X-Goog-Expires=3600'
        '&X-Goog-Signature=abc123def',
      );
      expect(out, contains('X-Goog-Signature=redacted'));
      expect(out, contains('X-Goog-Credential=redacted'));
      expect(out, isNot(contains('abc123def')));
      expect(out, contains('X-Goog-Expires=3600'));
    });

    test('hides Signature of a signed CDN video link', () {
      final out = redactTokenQuery(
        'https://video.apparule.com/v/a.m3u8?Expires=1767000000&KeyName=k1&Signature=zz_yy-xx',
      );
      expect(out, contains('Signature=redacted'));
      expect(out, isNot(contains('zz_yy-xx')));
      expect(out, contains('KeyName=k1'));
    });

    test('matches the names without case', () {
      expect(
        redactTokenQuery('https://x.test/a?SIGNATURE=s1&x-goog-signature=s2'),
        allOf(isNot(contains('s1')), isNot(contains('=s2'))),
      );
    });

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
