import 'dart:async';

import 'package:apparule/src/core/video/reel_video_controller.dart';
import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

/// A player that records what the video part asks of it.
class FakeReelVideoController extends ValueNotifier<ReelVideoValue>
    implements ReelVideoController {
  FakeReelVideoController(
    this.url, {
    this.failInitialize = false,
    this.opening,
  }) : super(const ReelVideoValue());

  final Uri url;
  final bool failInitialize;

  /// When set, the clip stays loading until it completes (a slow network).
  final Future<void>? opening;
  bool disposed = false;
  bool looping = false;
  double volume = 1;
  int plays = 0;
  int pauses = 0;

  bool get playing => value.playing;

  @override
  Future<void> initialize({bool audio = false}) async {
    if (failInitialize) throw StateError('cannot open $url');
    if (opening != null) await opening;
    value = value.copyWith(
      initialized: true,
      duration: const Duration(seconds: 5),
      size: const Size(720, 1280),
    );
  }

  @override
  Future<void> play() async {
    plays++;
    value = value.copyWith(playing: true);
  }

  @override
  Future<void> pause() async {
    pauses++;
    value = value.copyWith(playing: false);
  }

  @override
  Future<void> setVolume(double volume) async => this.volume = volume;

  @override
  Future<void> setLooping({required bool looping}) async =>
      this.looping = looping;

  @override
  Future<void> seekTo(Duration position) async =>
      value = value.copyWith(position: position);

  /// The clip moves on to [position], as the platform reports it.
  void tick(Duration position) => value = value.copyWith(position: position);

  void fail() => value = value.copyWith(hasError: true);

  @override
  Widget buildView() => SizedBox(key: ValueKey<String>('fake-video-$url'));

  @override
  Future<void> dispose() async {
    disposed = true;
    super.dispose();
  }
}

/// Every player the app opened, in order.
class FakeReelVideos {
  final List<FakeReelVideoController> created = <FakeReelVideoController>[];

  /// Players whose URL holds one of these open with an error.
  final List<String> failing = <String>[];

  /// While set, new players stay loading until it completes.
  Completer<void>? slow;

  ReelVideoController make(Uri url) {
    final failing = this.failing.any(url.toString().contains);
    if (failing) this.failing.clear();
    final c = FakeReelVideoController(
      url,
      failInitialize: failing,
      opening: slow?.future,
    );
    created.add(c);
    return c;
  }

  Iterable<FakeReelVideoController> get live =>
      created.where((c) => !c.disposed);

  Iterable<FakeReelVideoController> get playing => live.where((c) => c.playing);

  List<FakeReelVideoController> of(String path) =>
      created.where((c) => c.url.path.contains(path)).toList();

  Override get override =>
      reelVideoControllerFactoryProvider.overrideWithValue(make);
}
