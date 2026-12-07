import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:video_player/video_player.dart';

const Set<String> _videoExtensions = <String>{'mp4', 'mov', 'm4v', 'webm'};

/// True for a path that names a video file (a recorded or picked clip).
bool isVideoPath(String path) {
  final name = path.split('?').first;
  final dot = name.lastIndexOf('.');
  return dot >= 0 &&
      _videoExtensions.contains(name.substring(dot + 1).toLowerCase());
}

/// How long the clip at [path] runs, or null when the platform cannot read it.
Future<Duration?> clipLength(String path) async {
  final controller = VideoPlayerController.file(File(path));
  try {
    await controller.initialize();
    return controller.value.duration;
  } on Object {
    return null;
  } finally {
    await controller.dispose();
  }
}

/// A muted, looping preview of a local clip that fills its box.
class ClipPreview extends StatefulWidget {
  const ClipPreview({required this.path, this.fit = BoxFit.cover, super.key});

  final String path;
  final BoxFit fit;

  @override
  State<ClipPreview> createState() => _ClipPreviewState();
}

class _ClipPreviewState extends State<ClipPreview> {
  VideoPlayerController? _controller;

  @override
  void initState() {
    super.initState();
    unawaited(_open());
  }

  @override
  void didUpdateWidget(ClipPreview old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path) {
      final previous = _controller;
      _controller = null;
      unawaited(previous?.dispose());
      unawaited(_open());
    }
  }

  Future<void> _open() async {
    final path = widget.path;
    final controller = VideoPlayerController.file(File(path));
    try {
      await controller.initialize();
      await controller.setVolume(0);
      await controller.setLooping(true);
      if (!mounted || widget.path != path) {
        await controller.dispose();
        return;
      }
      await controller.play();
      setState(() => _controller = controller);
    } on Object {
      await controller.dispose();
    }
  }

  @override
  void dispose() {
    unawaited(_controller?.dispose());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return const SizedBox.expand();
    }
    return ClipRect(
      child: FittedBox(
        fit: widget.fit,
        child: SizedBox(
          width: controller.value.size.width,
          height: controller.value.size.height,
          child: VideoPlayer(controller),
        ),
      ),
    );
  }
}
