import 'package:apparule/src/core/video/reel_video_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

/// A player that records what the video part asks of it.
class FakeReelVideoController extends ValueNotifier<ReelVideoValue>
    implements ReelVideoController {
  FakeReelVideoController(this.url, {this.failInitialize = false})
    : super(const ReelVideoValue());

  final Uri url;
  final bool failInitialize;
  bool disposed = false;
  bool looping = false;
  double volume = 1;
  int plays = 0;
  int pauses = 0;

  bool get playing => value.playing;

  @override
  Future<void> initialize() async {
    if (failInitialize) throw StateError('cannot open $url');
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
  bool failNext = false;

  ReelVideoController make(Uri url) {
    final c = FakeReelVideoController(url, failInitialize: failNext);
    failNext = false;
    created.add(c);
    return c;
  }

  Iterable<FakeReelVideoController> get live =>
      created.where((c) => !c.disposed);

  Iterable<FakeReelVideoController> get playing =>
      live.where((c) => c.playing);

  List<FakeReelVideoController> of(String path) =>
      created.where((c) => c.url.path.contains(path)).toList();

  Override get override =>
      reelVideoControllerFactoryProvider.overrideWithValue(make);
}
