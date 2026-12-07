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

/// Opens the players and keeps the next Reel's one ready and paused, so a
/// swipe starts on a loaded clip. Warm players are let go when the app goes
/// to the background.
class ReelVideoPool with WidgetsBindingObserver {
  ReelVideoPool(this._factory) {
    WidgetsBinding.instance.addObserver(this);
  }

  final ReelVideoControllerFactory _factory;
  final Map<String, PooledVideo> _warm = <String, PooledVideo>{};

  /// The warm player for [url] (now the caller's to dispose), or a new one.
  PooledVideo acquire(Uri url) => _warm.remove('$url') ?? _open(url);

  /// Starts loading [url] without playing it; the two newest stay warm, so a
  /// swipe that has not yet taken its player never loses it.
  void warm(String url) {
    if (_warm.containsKey(url)) return;
    final Uri uri;
    try {
      uri = Uri.parse(url);
    } on FormatException {
      return;
    }
    _warm[url] = _open(uri);
    while (_warm.length > 2) {
      final oldest = _warm.keys.first;
      unawaited(_warm.remove(oldest)!.controller.dispose());
    }
  }

  PooledVideo _open(Uri url) {
    final c = _factory(url);
    final ready = c.initialize().then((_) => c.setLooping(looping: true));
    unawaited(ready.then((_) {}, onError: (Object _) {}));
    return PooledVideo(c, ready);
  }

  void clear() {
    for (final v in _warm.values) {
      unawaited(v.controller.dispose());
    }
    _warm.clear();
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
