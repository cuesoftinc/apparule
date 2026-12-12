import 'dart:async';

/// The one optimistic-send seam for desired-state actions (like, save,
/// repost, follow, comment like, block, mute, read): the caller flips its
/// own local state at once, then [request]s the new value.
///
/// Per key at most one send is in flight. A newer request while one flies
/// only replaces the wanted value (like, unlike, like sends like once and
/// then settles on the last value), so rapid taps coalesce and responses
/// can never land out of order. The send carries the desired state, never
/// a toggle, so the server's idempotent set applies it exactly once.
///
/// A failed send rolls the key back to the last value the server
/// confirmed, calls `onRolledBack`, and throws from the newest caller's
/// future only (earlier callers were superseded and complete normally).
class IntentQueue<T, R> {
  IntentQueue({
    required this.send,
    this.onConfirmed,
    this.onRolledBack,
    this.onIdle,
  });

  /// Sends `value` for `key`; the result reconciles local state.
  final Future<R> Function(String key, T value) send;

  /// A send of `value` was accepted and returned `result`; `stale` is true
  /// when a newer value is already waiting to be sent.
  final void Function(String key, T value, R result, {required bool stale})?
  onConfirmed;

  /// The send failed: the key returns to `confirmed`, the last accepted
  /// value (or the value it had before the first request).
  final void Function(String key, T confirmed, Object error)? onRolledBack;

  /// The key has nothing left to send (settled or rolled back).
  final void Function(String key)? onIdle;

  final Map<String, _Lane<T>> _lanes = <String, _Lane<T>>{};

  /// Whether `key` has a send in flight or waiting.
  bool isBusy(String key) => _lanes.containsKey(key);

  /// Number of keys with work in flight.
  int get busyCount => _lanes.length;

  /// Wants `key` to read `desired`; `confirmed` is the server's value now.
  /// Completes once `key` settles: normally when accepted or superseded,
  /// with the error when this was the newest request and the send failed.
  Future<void> request(String key, T desired, {required T confirmed}) {
    final existing = _lanes[key];
    if (existing != null) {
      existing.desired = desired;
      final previous = existing.newest;
      if (previous != null && !previous.isCompleted) previous.complete();
      final waiter = Completer<void>();
      existing.newest = waiter;
      return waiter.future;
    }
    final lane = _Lane<T>(confirmed: confirmed, desired: desired);
    final waiter = Completer<void>();
    lane.newest = waiter;
    _lanes[key] = lane;
    unawaited(_drain(key, lane));
    return waiter.future;
  }

  Future<void> _drain(String key, _Lane<T> lane) async {
    while (lane.desired != lane.confirmed) {
      final value = lane.desired;
      final R result;
      try {
        result = await send(key, value);
      } on Object catch (error) {
        _lanes.remove(key);
        onRolledBack?.call(key, lane.confirmed, error);
        onIdle?.call(key);
        final waiter = lane.newest;
        if (waiter != null && !waiter.isCompleted) waiter.completeError(error);
        return;
      }
      lane.confirmed = value;
      onConfirmed?.call(key, value, result, stale: lane.desired != value);
    }
    _lanes.remove(key);
    onIdle?.call(key);
    final waiter = lane.newest;
    if (waiter != null && !waiter.isCompleted) waiter.complete();
  }
}

class _Lane<T> {
  _Lane({required this.confirmed, required this.desired});

  T confirmed;
  T desired;
  Completer<void>? newest;
}
