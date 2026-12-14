import 'dart:async';

import 'package:apparule/src/core/video/reel_video_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A player and the moment it is ready to play.
class PooledVideo {
  PooledVideo(this.controller, this.ready);

  final ReelVideoController controller;
  final Future<void> ready;
}

/// Opens the players, keeps the next Reel's one ready and paused so a swipe
/// starts on a loaded clip, and parks the last few players a video let go
/// (paused, where they stopped, with what they had loaded) so a swipe or a
/// scroll back resumes them instead of loading the clip again. Every player
/// is let go when the app goes to the background.
class ReelVideoPool with WidgetsBindingObserver {
  ReelVideoPool(this._factory) {
    WidgetsBinding.instance.addObserver(this);
  }

  /// Players opened ahead of a swipe.
  static const int maxWarm = 2;

  /// Players a video let go, kept paused for a return.
  static const int maxParked = 2;

  final ReelVideoControllerFactory _factory;
  final Map<String, PooledVideo> _warm = <String, PooledVideo>{};
  final Map<String, PooledVideo> _parked = <String, PooledVideo>{};

  /// The parked or warm player for [url] (now the caller's to dispose), or a
  /// new one.
  PooledVideo acquire(Uri url) =>
      _parked.remove('$url') ?? _warm.remove('$url') ?? _open(url);

  /// Whether a player for [url] is already open in the pool.
  bool holds(String url) => _parked.containsKey(url) || _warm.containsKey(url);

  /// Starts loading [url] without playing it; the two newest stay warm, so a
  /// swipe that has not yet taken its player never loses it.
  void warm(String url) {
    if (holds(url)) return;
    final Uri uri;
    try {
      uri = Uri.parse(url);
    } on FormatException {
      return;
    }
    _warm[url] = _open(uri);
    _trim(_warm, maxWarm);
  }

  /// Takes back a player its video no longer shows: paused, kept where it
  /// stopped. The oldest parked player is disposed past [maxParked].
  void park(Uri url, PooledVideo video) {
    final key = '$url';
    final old = _parked.remove(key) ?? _warm.remove(key);
    if (old != null && old.controller != video.controller) {
      unawaited(old.controller.dispose());
    }
    unawaited(video.controller.pause().then((_) {}, onError: (Object _) {}));
    _parked[key] = video;
    _trim(_parked, maxParked);
  }

  void _trim(Map<String, PooledVideo> players, int max) {
    while (players.length > max) {
      final oldest = players.keys.first;
      unawaited(players.remove(oldest)!.controller.dispose());
    }
  }

  PooledVideo _open(Uri url) {
    final c = _factory(url);
    final ready = c.initialize().then((_) => c.setLooping(looping: true));
    unawaited(ready.then((_) {}, onError: (Object _) {}));
    return PooledVideo(c, ready);
  }

  void clear() {
    for (final v in <PooledVideo>[..._warm.values, ..._parked.values]) {
      unawaited(v.controller.dispose());
    }
    _warm.clear();
    _parked.clear();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) clear();
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    clear();
  }
}

final Provider<ReelVideoPool> reelVideoPoolProvider = Provider<ReelVideoPool>((
  ref,
) {
  final pool = ReelVideoPool(ref.watch(reelVideoControllerFactoryProvider));
  ref.onDispose(pool.dispose);
  return pool;
});
