import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/tryon/domain/render_limit.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 12, 17, 10);

  test('reads the reason, size and reset the API names', () {
    final limit = RenderLimit.of(
      RateLimitedError(
        'x',
        details: const <String, Object?>{
          'reason': 'render_day_limit',
          'limit': 20,
          'reset_at': '2026-12-18T06:00:00Z',
        },
      ),
      now: now,
    );
    expect(limit.isDay, isTrue);
    expect(limit.max, 20);
    expect(limit.resetAt, DateTime.utc(2026, 12, 18, 6));
  });

  test('an hourly limit is not the day limit', () {
    final limit = RenderLimit.of(
      RateLimitedError(
        'x',
        details: const <String, Object?>{
          'reason': 'render_portrait_hour_limit',
          'limit': 3,
          'reset_at': '2026-12-17T10:40:00Z',
        },
      ),
      now: now,
    );
    expect(limit.reason, RenderLimitReason.hour);
    expect(limit.isDay, isFalse);
  });

  test('without details only Retry-After says when, and not which limit', () {
    final limit = RenderLimit.of(
      RateLimitedError('x', retryAfter: const Duration(seconds: 90)),
      now: now,
    );
    expect(limit.reason, isNull);
    expect(limit.resetAt, now.add(const Duration(seconds: 90)));
  });

  test('an unknown reason, a bad date and a foreign error know nothing', () {
    final odd = RenderLimit.of(
      RateLimitedError(
        'x',
        details: const <String, Object?>{'reason': 'other', 'reset_at': 'soon'},
      ),
      now: now,
    );
    expect(odd.reason, isNull);
    expect(odd.resetAt, isNull);
    expect(RenderLimit.of(StateError('offline')).resetAt, isNull);
  });
}
