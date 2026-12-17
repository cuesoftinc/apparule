import 'package:apparule/src/core/data/api_errors.dart';

/// Which limit refused a Try On or portrait picture (`details.reason` of the
/// API's 429).
enum RenderLimitReason { day, hour }

/// Why a picture was refused with a 429 and when asking works again: the API
/// names the limit, its size and the moment it lifts (`details.reason`,
/// `limit`, `reset_at`); a 429 without them has only the `Retry-After` wait.
class RenderLimit {
  const RenderLimit({this.reason, this.max, this.resetAt});

  /// The limit of a refusal [error]; [now] is the clock `Retry-After`
  /// counts from.
  factory RenderLimit.of(Object error, {DateTime? now}) {
    if (error is! RateLimitedError) return const RenderLimit();
    final details = error.details ?? const <String, Object?>{};
    final reason = switch (details['reason']) {
      'render_day_limit' => RenderLimitReason.day,
      'render_post_hour_limit' ||
      'render_portrait_hour_limit' => RenderLimitReason.hour,
      _ => null,
    };
    final limit = details['limit'];
    var resetAt = switch (details['reset_at']) {
      final String text => DateTime.tryParse(text),
      _ => null,
    };
    final wait = error.retryAfter;
    if (resetAt == null && wait != null && wait > Duration.zero) {
      resetAt = (now ?? DateTime.now()).add(wait);
    }
    return RenderLimit(
      reason: reason,
      max: limit is int ? limit : null,
      resetAt: resetAt,
    );
  }

  /// Null when the API did not say which limit it was.
  final RenderLimitReason? reason;

  /// The size of the limit, when named.
  final int? max;

  /// When asking works again, when the API said.
  final DateTime? resetAt;

  /// True for the 24-hour cap: waiting a few minutes will not help.
  bool get isDay => reason == RenderLimitReason.day;
}
