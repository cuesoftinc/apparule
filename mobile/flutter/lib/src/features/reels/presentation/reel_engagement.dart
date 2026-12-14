import 'dart:math' as math;

import 'package:apparule/src/core/async/intent_queue.dart';
import 'package:apparule/src/features/reels/data/reel_repository.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'reel_engagement.g.dart';

/// The viewer's like, repost and save on Reels, optimistic like the post
/// engagement: a tap flips the Reel's local copy THIS frame, the wanted
/// state is sent in the background (rapid taps coalesce to the last), the
/// server's count reconciles when it lands, and a failure rolls back.
/// Every surface that draws a Reel reads [shown], so the feed card and the
/// Reels player agree.
@Riverpod(keepAlive: true)
class ReelEngagement extends _$ReelEngagement {
  @override
  Map<String, Reel> build() => const <String, Reel>{};

  late final IntentQueue<bool, Reel> _queue = IntentQueue<bool, Reel>(
    send: (key, on) {
      final (kind, id) = _split(key);
      final repository = ref.read(reelRepositoryProvider);
      return switch (kind) {
        'like' => repository.setLiked(id, on: on),
        'save' => repository.setSaved(id, on: on),
        _ => repository.setReposted(id, on: on),
      };
    },
    onConfirmed: (key, on, server, {required stale}) {
      if (stale) return;
      final (kind, id) = _split(key);
      _change(id, (r) => _withServerCount(r, kind, server));
    },
    onRolledBack: (key, confirmed, error) {
      final (kind, id) = _split(key);
      _change(id, (r) => _flag(r, kind, confirmed));
    },
  );

  static (String, String) _split(String key) {
    final cut = key.indexOf(':');
    return (key.substring(0, cut), key.substring(cut + 1));
  }

  /// [base] with the viewer's local engagement.
  Reel shown(Reel base) => over(base, state[base.id]);

  /// [base] with the engagement of [local], the copy a tap stored. The
  /// playlist stays [base]'s: a copy stored from a card read without one (or
  /// with one since expired) must never stop the clip playing where the Reel
  /// is read again with it.
  static Reel over(Reel base, Reel? local) => local == null
      ? base
      : base.videoAsset == null
      ? local
      : local.copyWith(
          videoAsset: base.videoAsset,
          fetchedAt: base.fetchedAt,
        );

  Future<void> setLiked(Reel base, {required bool on}) =>
      _set(base, 'like', on);

  Future<void> setSaved(Reel base, {required bool on}) =>
      _set(base, 'save', on);

  Future<void> setReposted(Reel base, {required bool on}) =>
      _set(base, 'repost', on);

  Future<void> _set(Reel base, String kind, bool on) {
    final current = shown(base);
    state = <String, Reel>{...state, base.id: _flag(current, kind, on)};
    return _queue.request(
      '$kind:${base.id}',
      on,
      confirmed: _on(current, kind),
    );
  }

  /// Takes a Reel read back from the server (a comment posted, a refresh).
  void reconcile(Reel server) {
    if (_queue.busyCount == 0) {
      state = <String, Reel>{...state, server.id: server};
    }
  }

  void _change(String id, Reel Function(Reel) change) {
    final current = state[id];
    if (current == null) return;
    state = <String, Reel>{...state, id: change(current)};
  }

  static bool _on(Reel r, String kind) => switch (kind) {
    'like' => r.liked,
    'save' => r.saved,
    _ => r.reposted,
  };

  static Reel _flag(Reel r, String kind, bool on) {
    if (_on(r, kind) == on) return r;
    final step = on ? 1 : -1;
    return switch (kind) {
      'like' => r.copyWith(liked: on, likes: math.max(0, r.likes + step)),
      'save' => r.copyWith(saved: on, saves: math.max(0, r.saves + step)),
      _ => r.copyWith(reposted: on, reposts: math.max(0, r.reposts + step)),
    };
  }

  static Reel _withServerCount(Reel r, String kind, Reel server) =>
      switch (kind) {
        'like' => r.copyWith(likes: server.likes),
        'save' => r.copyWith(saves: server.saves),
        _ => r.copyWith(reposts: server.reposts),
      };
}
