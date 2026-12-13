import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

/// What the video part needs to know about a player.
@immutable
class ReelVideoValue {
  const ReelVideoValue({
    this.initialized = false,
    this.playing = false,
    this.buffering = false,
    this.hasError = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.size = Size.zero,
  });

  final bool initialized;
  final bool playing;
  final bool buffering;
  final bool hasError;
  final Duration position;
  final Duration duration;
  final Size size;

  /// A frame has been drawn: the clip is ready and has moved on from 0.
  bool get firstFrame => initialized && position > Duration.zero;

  /// 0 to 1 along the clip.
  double get progress => duration.inMilliseconds <= 0
      ? 0
      : (position.inMilliseconds / duration.inMilliseconds).clamp(0, 1);

  ReelVideoValue copyWith({
    bool? initialized,
    bool? playing,
    bool? buffering,
    bool? hasError,
    Duration? position,
    Duration? duration,
    Size? size,
  }) => ReelVideoValue(
    initialized: initialized ?? this.initialized,
    playing: playing ?? this.playing,
    buffering: buffering ?? this.buffering,
    hasError: hasError ?? this.hasError,
    position: position ?? this.position,
    duration: duration ?? this.duration,
    size: size ?? this.size,
  );

  @override
  bool operator ==(Object other) =>
      other is ReelVideoValue &&
      other.initialized == initialized &&
      other.playing == playing &&
      other.buffering == buffering &&
      other.hasError == hasError &&
      other.position == position &&
      other.duration == duration &&
      other.size == size;

  @override
  int get hashCode => Object.hash(
    initialized,
    playing,
    buffering,
    hasError,
    position,
    duration,
    size,
  );
}

/// The seam between the video part and the platform player: widget tests
/// use a fake, the app uses [VideoPlayerReelController].
abstract class ReelVideoController implements ValueListenable<ReelVideoValue> {
  Future<void> initialize();
  Future<void> play();
  Future<void> pause();
  Future<void> setVolume(double volume);
  Future<void> setLooping({required bool looping});
  Future<void> seekTo(Duration position);

  /// The picture of the clip; sized by [ReelVideoValue.size].
  Widget buildView();
  Future<void> dispose();
}

typedef ReelVideoControllerFactory = ReelVideoController Function(Uri url);

/// Makes the platform player for a manifest or file URL.
final Provider<ReelVideoControllerFactory> reelVideoControllerFactoryProvider =
    Provider<ReelVideoControllerFactory>(
      (ref) => VideoPlayerReelController.new,
    );

/// The first-party `video_player` plugin: AVPlayer on iOS and ExoPlayer on
/// Android, both of which play HLS manifests.
class VideoPlayerReelController extends ValueNotifier<ReelVideoValue>
    implements ReelVideoController {
  /// An `asset:///<bundled path>` URL plays a bundled clip.
  VideoPlayerReelController(Uri url)
    : _inner = url.scheme == 'asset'
          ? VideoPlayerController.asset(
              url.path.substring(1),
              videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
            )
          : VideoPlayerController.networkUrl(
              url,
              formatHint: url.path.endsWith('.m3u8') ? VideoFormat.hls : null,
              videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
            ),
      super(const ReelVideoValue()) {
    _inner.addListener(_sync);
  }

  final VideoPlayerController _inner;

  void _sync() {
    final v = _inner.value;
    value = ReelVideoValue(
      initialized: v.isInitialized,
      playing: v.isPlaying,
      buffering: v.isBuffering,
      hasError: v.hasError,
      position: v.position,
      duration: v.duration,
      size: v.size,
    );
  }

  @override
  Future<void> initialize() => _inner.initialize();

  @override
  Future<void> play() => _inner.play();

  @override
  Future<void> pause() => _inner.pause();

  @override
  Future<void> setVolume(double volume) => _inner.setVolume(volume);

  @override
  Future<void> setLooping({required bool looping}) =>
      _inner.setLooping(looping);

  @override
  Future<void> seekTo(Duration position) => _inner.seekTo(position);

  @override
  Widget buildView() => VideoPlayer(_inner);

  @override
  Future<void> dispose() async {
    _inner.removeListener(_sync);
    await _inner.dispose();
    super.dispose();
  }
}
