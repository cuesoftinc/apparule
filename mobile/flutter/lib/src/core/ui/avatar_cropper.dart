import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/jpeg_encoder.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Which part of a picture a square crop takes, and how big the picture it
/// writes is. The window is always a square; the picture can be moved under
/// it and zoomed, never so far that the window shows past an edge.
///
/// [zoom] 1 fits the picture's short side to the window; [focus] is the
/// point of the picture (in its own pixels) under the window's centre.
@immutable
class AvatarCrop {
  const AvatarCrop({
    required this.imageWidth,
    required this.imageHeight,
    this.zoom = 1,
    this._focus,
  });

  /// The most the picture can be zoomed in.
  static const double maxZoom = 6;

  /// The longest side of the picture written, in pixels.
  static const int maxSide = 1024;

  final double imageWidth;
  final double imageHeight;
  final double zoom;
  final Offset? _focus;

  /// The picture point under the window's centre, kept inside the picture.
  Offset get focus {
    final half = side / 2;
    final centre = _focus ?? Offset(imageWidth / 2, imageHeight / 2);
    return Offset(
      centre.dx.clamp(half, imageWidth - half),
      centre.dy.clamp(half, imageHeight - half),
    );
  }

  /// The side of the taken square, in the picture's own pixels.
  double get side => math.min(imageWidth, imageHeight) / zoom;

  /// The taken square, in the picture's own pixels.
  Rect get source => Rect.fromCenter(center: focus, width: side, height: side);

  /// The side of the picture written: [maxSide], and never more than the
  /// pixels the window takes (a small picture is not stretched).
  int outputSide({int max = maxSide}) =>
      math.max(1, math.min(max, side.floor()));

  /// Moved by [delta] window pixels, the way a finger drags the picture.
  AvatarCrop panned(Offset delta, {required double window}) {
    final pixels = window / side;
    return AvatarCrop(
      imageWidth: imageWidth,
      imageHeight: imageHeight,
      zoom: zoom,
      focus: focus - delta / pixels,
    );
  }

  /// Zoomed by [factor] with the picture point under [around] (window pixels
  /// from the window's centre) staying under it.
  AvatarCrop zoomed(
    double factor, {
    required double window,
    Offset around = Offset.zero,
  }) {
    final next = (zoom * factor).clamp(1.0, maxZoom);
    final held = focus + around / (window / side);
    final nextSide = math.min(imageWidth, imageHeight) / next;
    return AvatarCrop(
      imageWidth: imageWidth,
      imageHeight: imageHeight,
      zoom: next,
      focus: held - around / (window / nextSide),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is AvatarCrop &&
      other.imageWidth == imageWidth &&
      other.imageHeight == imageHeight &&
      other.zoom == zoom &&
      other.focus == focus;

  @override
  int get hashCode => Object.hash(imageWidth, imageHeight, zoom, focus);
}

/// The state of one crop: the picture, the crop on it, and the writing of
/// the square JPEG. The [AvatarCropper] shows it and feeds it the gestures.
class AvatarCropController extends ChangeNotifier {
  ImageInfo? _info;
  AvatarCrop? _crop;
  bool _failed = false;

  /// The crop, once the picture is loaded.
  AvatarCrop? get crop => _crop;

  /// The loaded picture.
  ui.Image? get image => _info?.image;

  /// The picture is loaded and can be cropped.
  bool get isReady => _crop != null;

  /// The picture could not be opened.
  bool get failed => _failed;

  /// Takes [info] as the picture to crop (the controller keeps its own copy).
  void showImage(ImageInfo info) {
    final kept = info.clone();
    _info?.dispose();
    _info = kept;
    _failed = false;
    _crop = AvatarCrop(
      imageWidth: kept.image.width.toDouble(),
      imageHeight: kept.image.height.toDouble(),
    );
    notifyListeners();
  }

  /// The picture could not be opened.
  void markFailed() {
    _failed = true;
    notifyListeners();
  }

  /// Back to the whole picture, centred.
  void reset() {
    final crop = _crop;
    if (crop == null) return;
    _crop = AvatarCrop(
      imageWidth: crop.imageWidth,
      imageHeight: crop.imageHeight,
    );
    notifyListeners();
  }

  void pan(Offset delta, {required double window}) {
    final crop = _crop;
    if (crop == null) return;
    _crop = crop.panned(delta, window: window);
    notifyListeners();
  }

  void zoom(
    double factor, {
    required double window,
    Offset around = Offset.zero,
  }) {
    final crop = _crop;
    if (crop == null) return;
    _crop = crop.zoomed(factor, window: window, around: around);
    notifyListeners();
  }

  /// The square JPEG of the crop: [AvatarCrop.maxSide] on a side, or the
  /// pixels the window takes when that is fewer.
  Future<Uint8List> renderJpeg({int maxSide = AvatarCrop.maxSide}) async {
    final info = _info;
    final crop = _crop;
    if (info == null || crop == null) {
      throw StateError('No picture to crop');
    }
    final side = crop.outputSide(max: maxSide);
    final recorder = ui.PictureRecorder();
    ui.Canvas(recorder).drawImageRect(
      info.image,
      crop.source,
      Rect.fromLTWH(0, 0, side.toDouble(), side.toDouble()),
      Paint()
        ..filterQuality = FilterQuality.high
        ..isAntiAlias = true,
    );
    final picture = recorder.endRecording();
    final drawn = await picture.toImage(side, side);
    final data = await drawn.toByteData(
      format: ui.ImageByteFormat.rawStraightRgba,
    );
    drawn.dispose();
    picture.dispose();
    final pixels = data!.buffer.asUint8List();
    return compute(_encode, (pixels, side));
  }

  static Uint8List _encode((Uint8List, int) job) =>
      encodeJpeg(job.$1, width: job.$2, height: job.$2);

  /// [renderJpeg] written to a file of its own in the temp folder; its path.
  /// [discard] removes it.
  Future<String> renderToFile({int maxSide = AvatarCrop.maxSide}) async {
    final bytes = await renderJpeg(maxSide: maxSide);
    final folder = await Directory.systemTemp.createTemp(_folderPrefix);
    final file = File('${folder.path}/avatar.jpg');
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }

  static const String _folderPrefix = 'avatar_';

  /// Deletes a file [renderToFile] wrote, and its folder.
  static Future<void> discard(String path) async {
    final folder = File(path).parent;
    if (folder.uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .last
        .startsWith(_folderPrefix)) {
      try {
        await folder.delete(recursive: true);
      } on FileSystemException {
        // Already gone.
      }
    }
  }

  @override
  void dispose() {
    _info?.dispose();
    _info = null;
    super.dispose();
  }
}

/// AvatarCropper — a square window over a picture the person moves and
/// scales (drag, pinch, the wheel, the arrow and plus and minus keys, or the
/// zoom actions of a screen reader), with a circular guide showing what the
/// round avatar keeps; the picture written is the whole square.
class AvatarCropper extends StatefulWidget {
  const AvatarCropper({
    required this.image,
    required this.controller,
    super.key,
  });

  final ImageProvider<Object> image;
  final AvatarCropController controller;

  @override
  State<AvatarCropper> createState() => _AvatarCropperState();
}

class _AvatarCropperState extends State<AvatarCropper> {
  ImageStream? _stream;
  late final ImageStreamListener _listener = ImageStreamListener(
    (info, _) {
      widget.controller.showImage(info);
      _release();
    },
    onError: (error, stack) {
      widget.controller.markFailed();
      _release();
    },
  );
  double _lastScale = 1;
  double _window = 1;
  bool _focused = false;

  static const double _keyStep = 24;
  static const double _zoomStep = 1.15;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(AvatarCropper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.image != widget.image) _resolve();
  }

  void _resolve() {
    _release();
    _stream = widget.image.resolve(createLocalImageConfiguration(context))
      ..addListener(_listener);
  }

  void _release() {
    _stream?.removeListener(_listener);
    _stream = null;
  }

  @override
  void dispose() {
    _release();
    super.dispose();
  }

  void _zoom(double factor, [Offset around = Offset.zero]) =>
      widget.controller.zoom(factor, window: _window, around: around);

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final controller = widget.controller;
    if (key == LogicalKeyboardKey.arrowLeft) {
      controller.pan(const Offset(_keyStep, 0), window: _window);
    } else if (key == LogicalKeyboardKey.arrowRight) {
      controller.pan(const Offset(-_keyStep, 0), window: _window);
    } else if (key == LogicalKeyboardKey.arrowUp) {
      controller.pan(const Offset(0, _keyStep), window: _window);
    } else if (key == LogicalKeyboardKey.arrowDown) {
      controller.pan(const Offset(0, -_keyStep), window: _window);
    } else if (key == LogicalKeyboardKey.equal ||
        key == LogicalKeyboardKey.add ||
        key == LogicalKeyboardKey.numpadAdd) {
      _zoom(_zoomStep);
    } else if (key == LogicalKeyboardKey.minus ||
        key == LogicalKeyboardKey.numpadSubtract) {
      _zoom(1 / _zoomStep);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final l10n = context.l10n;
    return LayoutBuilder(
      builder: (context, box) {
        _window = math.min(box.maxWidth, box.maxHeight);
        return ListenableBuilder(
          listenable: widget.controller,
          builder: (context, _) {
            final controller = widget.controller;
            final crop = controller.crop;
            final image = controller.image;
            Widget window;
            if (crop == null || image == null) {
              window = controller.failed
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(AppSpaceTokens.s16),
                        child: Text(
                          l10n.editProfileCropLoadFailed,
                          textAlign: TextAlign.center,
                          style: context.appType.body.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ),
                    )
                  : const SizedBox.expand(child: SkeletonFill());
            } else {
              window = CustomPaint(
                painter: _CropPainter(
                  image: image,
                  crop: crop,
                  scrim: colors.bgGround.withValues(alpha: 0.72),
                  guide: colors.textOnMedia,
                ),
              );
            }
            return Semantics(
              container: true,
              label: l10n.editProfileCropArea,
              customSemanticsActions: <CustomSemanticsAction, VoidCallback>{
                CustomSemanticsAction(label: l10n.editProfileCropZoomIn): () =>
                    _zoom(_zoomStep),
                CustomSemanticsAction(label: l10n.editProfileCropZoomOut): () =>
                    _zoom(1 / _zoomStep),
              },
              child: Focus(
                onKeyEvent: _onKey,
                onFocusChange: (focused) => setState(() => _focused = focused),
                child: MouseRegion(
                  cursor: SystemMouseCursors.grab,
                  child: Listener(
                    onPointerSignal: (event) {
                      if (event is! PointerScrollEvent) return;
                      GestureBinding.instance.pointerSignalResolver.register(
                        event,
                        (event) {
                          final scroll = event as PointerScrollEvent;
                          _zoom(
                            math.exp(-scroll.scrollDelta.dy / 300),
                            scroll.localPosition - Offset(_window, _window) / 2,
                          );
                        },
                      );
                    },
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onScaleStart: (_) => _lastScale = 1,
                      onScaleUpdate: (details) {
                        widget.controller
                          ..pan(details.focalPointDelta, window: _window)
                          ..zoom(
                            details.scale / _lastScale,
                            window: _window,
                            around:
                                details.localFocalPoint -
                                Offset(_window, _window) / 2,
                          );
                        _lastScale = details.scale;
                      },
                      child: DecoratedBox(
                        position: DecorationPosition.foreground,
                        decoration: BoxDecoration(
                          border: _focused
                              ? Border.all(color: colors.focusRing, width: 2)
                              : null,
                        ),
                        child: ClipRect(
                          child: ColoredBox(
                            color: colors.bgRaised,
                            child: SizedBox.square(
                              dimension: _window,
                              child: window,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _CropPainter extends CustomPainter {
  const _CropPainter({
    required this.image,
    required this.crop,
    required this.scrim,
    required this.guide,
  });

  final ui.Image image;
  final AvatarCrop crop;
  final Color scrim;
  final Color guide;

  @override
  void paint(Canvas canvas, Size size) {
    final window = Offset.zero & size;
    canvas.drawImageRect(
      image,
      crop.source,
      window,
      Paint()..filterQuality = FilterQuality.medium,
    );
    final circle = Rect.fromCircle(
      center: window.center,
      radius: size.shortestSide / 2,
    );
    canvas
      ..drawPath(
        Path()
          ..fillType = PathFillType.evenOdd
          ..addRect(window)
          ..addOval(circle),
        Paint()..color = scrim,
      )
      ..drawOval(
        circle.deflate(0.75),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = guide,
      );
  }

  @override
  bool shouldRepaint(_CropPainter old) =>
      old.image != image ||
      old.crop != crop ||
      old.scrim != scrim ||
      old.guide != guide;
}

/// AvatarCropPage — the crop step of a new profile photo: Cancel and Choose
/// either side of "Move and Scale", the [AvatarCropper] under them. Pops the
/// path of the square JPEG it wrote on Choose, null on Cancel.
class AvatarCropPage extends StatefulWidget {
  const AvatarCropPage({required this.image, super.key});

  final ImageProvider<Object> image;

  /// Opens the crop step over the screen; the written file's path, or null
  /// when the person cancels.
  static Future<String?> show(
    BuildContext context, {
    required ImageProvider<Object> image,
  }) => Navigator.of(context, rootNavigator: true).push<String>(
    MaterialPageRoute<String>(
      fullscreenDialog: true,
      builder: (context) => AvatarCropPage(image: image),
    ),
  );

  @override
  State<AvatarCropPage> createState() => _AvatarCropPageState();
}

class _AvatarCropPageState extends State<AvatarCropPage> {
  final AvatarCropController _controller = AvatarCropController();
  bool _writing = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      if (!mounted) return;
      // A cached picture reports while the tree is still building.
      if (WidgetsBinding.instance.schedulerPhase ==
          SchedulerPhase.persistentCallbacks) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() {});
        });
        return;
      }
      setState(() {});
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _choose() async {
    if (_writing || !_controller.isReady) return;
    setState(() => _writing = true);
    try {
      final path = await _controller.renderToFile();
      if (mounted) Navigator.of(context).pop(path);
    } on Object {
      if (mounted) {
        _controller.markFailed();
        setState(() => _writing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final ready = _controller.isReady && !_writing;
    return Scaffold(
      backgroundColor: colors.bgGround,
      body: SafeArea(
        child: Column(
          children: <Widget>[
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpaceTokens.s8,
                vertical: AppSpaceTokens.s4,
              ),
              child: Row(
                spacing: AppSpaceTokens.s8,
                children: <Widget>[
                  AppHeaderAction(
                    label: l10n.sheetCancel,
                    onPressed: _writing
                        ? null
                        : () => Navigator.of(context).pop(),
                  ),
                  Expanded(
                    child: Text(
                      l10n.editProfileCropTitle,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: type.bodyStrong.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                  AppHeaderAction(
                    label: l10n.editProfileCropChoose,
                    onPressed: ready ? () => unawaited(_choose()) : null,
                  ),
                ],
              ),
            ),
            Expanded(
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpaceTokens.s16),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: 480,
                      maxHeight: 480,
                    ),
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: AvatarCropper(
                        image: widget.image,
                        controller: _controller,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpaceTokens.s20,
                0,
                AppSpaceTokens.s20,
                AppSpaceTokens.s24,
              ),
              child: _writing
                  ? Center(child: SkeletonText(style: type.caption, width: 200))
                  : Text(
                      l10n.editProfileCropHint,
                      textAlign: TextAlign.center,
                      style: type.caption.copyWith(color: colors.textSecondary),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
