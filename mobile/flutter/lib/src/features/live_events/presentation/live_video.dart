import 'dart:async';

import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:video_player/video_player.dart';

/// Builds the picture of a live stream: the HLS [url] playing over the
/// [poster], and a call to [onError] when the player cannot play it.
typedef LiveVideoBuilder =
    Widget Function(
      BuildContext context, {
      required String url,
      required ImageProvider<Object>? poster,
      required VoidCallback onError,
      required VoidCallback onPlaying,
    });

/// The live picture the app draws; tests override it with a still.
final liveVideoBuilderProvider = Provider<LiveVideoBuilder>(
  (ref) =>
      (
        context, {
        required url,
        required poster,
        required onError,
        required onPlaying,
      }) => LiveVideo(
        url: url,
        poster: poster,
        onError: onError,
        onPlaying: onPlaying,
      ),
);

/// Plays an HLS live manifest full bleed. The poster shows until the first
/// frame; a stream that cannot play, or fails while playing, reports it once
/// so the screen can say it is reconnecting.
class LiveVideo extends StatefulWidget {
  const LiveVideo({
    required this.url,
    required this.poster,
    required this.onError,
    required this.onPlaying,
    super.key,
  });

  final String url;
  final ImageProvider<Object>? poster;
  final VoidCallback onError;
  final VoidCallback onPlaying;

  @override
  State<LiveVideo> createState() => _LiveVideoState();
}

class _LiveVideoState extends State<LiveVideo> {
  VideoPlayerController? _controller;
  bool _failed = false;
  bool _playing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_start());
  }

  @override
  void didUpdateWidget(LiveVideo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) {
      unawaited(_release());
      _failed = false;
      _playing = false;
      unawaited(_start());
    }
  }

  Future<void> _start() async {
    final controller = VideoPlayerController.networkUrl(
      Uri.parse(widget.url),
      videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
    );
    _controller = controller;
    controller.addListener(_listen);
    try {
      await controller.initialize();
      if (!mounted || _controller != controller) return;
      await controller.setVolume(1);
      await controller.play();
      if (mounted) setState(() {});
    } on Object {
      _fail();
    }
  }

  void _listen() {
    final controller = _controller;
    if (controller == null || !mounted) return;
    final value = controller.value;
    if (value.hasError) {
      _fail();
      return;
    }
    if (value.isPlaying && !value.isBuffering && !_playing) {
      _playing = true;
      widget.onPlaying();
      setState(() {});
    }
  }

  void _fail() {
    if (_failed || !mounted) return;
    _failed = true;
    widget.onError();
    setState(() {});
  }

  Future<void> _release() async {
    final controller = _controller;
    _controller = null;
    controller?.removeListener(_listen);
    await controller?.dispose();
  }

  @override
  void dispose() {
    unawaited(_release());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    final ready = controller != null && controller.value.isInitialized;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        AppPhoto(image: widget.poster),
        if (ready && _playing && !_failed)
          FittedBox(
            fit: BoxFit.cover,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              width: controller.value.size.width,
              height: controller.value.size.height,
              child: VideoPlayer(controller),
            ),
          ),
      ],
    );
  }
}
