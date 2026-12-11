import 'dart:async';
import 'dart:ui' as ui;

import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

/// One stroke of the sketch: the points a finger or Apple Pencil crossed,
/// in the canvas's own coordinates.
@immutable
class SketchStroke {
  const SketchStroke({
    required this.colour,
    required this.width,
    required this.points,
  });

  final Color colour;
  final double width;
  final List<Offset> points;
}

/// What is drawn on the sketch canvas, with undo and clear. The canvas
/// widget and the PNG both read it.
class SketchController extends ChangeNotifier {
  SketchController({
    this.colour = AppFixedColors.darkInk,
    this.width = 4,
  });

  final List<SketchStroke> _strokes = <SketchStroke>[];
  List<Offset>? _live;
  Color colour;
  double width;

  List<SketchStroke> get strokes => List<SketchStroke>.unmodifiable(_strokes);

  bool get isEmpty => _strokes.isEmpty && _live == null;

  bool get canUndo => _strokes.isNotEmpty;

  void setColour(Color value) {
    colour = value;
    notifyListeners();
  }

  void setWidth(double value) {
    width = value;
    notifyListeners();
  }

  void begin(Offset at) {
    _live = <Offset>[at];
    _strokes.add(SketchStroke(colour: colour, width: width, points: _live!));
    notifyListeners();
  }

  void extend(Offset at) {
    _live?.add(at);
    notifyListeners();
  }

  void end() {
    _live = null;
    notifyListeners();
  }

  void undo() {
    if (_strokes.isEmpty) return;
    _strokes.removeLast();
    _live = null;
    notifyListeners();
  }

  void clear() {
    _strokes.clear();
    _live = null;
    notifyListeners();
  }

  /// The sketch as a PNG of [size] logical pixels at [pixelRatio], on white
  /// paper.
  Future<Uint8List> toPng(Size size, {double pixelRatio = 2}) async {
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)..scale(pixelRatio);
    SketchPainter(this, paper: AppFixedColors.paper).paint(canvas, size);
    final picture = recorder.endRecording();
    final image = await picture.toImage(
      (size.width * pixelRatio).round(),
      (size.height * pixelRatio).round(),
    );
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    picture.dispose();
    return data!.buffer.asUint8List();
  }
}

/// Draws [controller]'s strokes on [paper].
class SketchPainter extends CustomPainter {
  SketchPainter(this.controller, {required this.paper})
    : super(repaint: controller);

  final SketchController controller;
  final Color paper;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = paper);
    for (final stroke in controller.strokes) {
      final paint = Paint()
        ..color = stroke.colour
        ..strokeWidth = stroke.width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      if (stroke.points.length == 1) {
        canvas.drawCircle(
          stroke.points.first,
          stroke.width / 2,
          Paint()..color = stroke.colour,
        );
        continue;
      }
      final path = Path()
        ..moveTo(stroke.points.first.dx, stroke.points.first.dy);
      for (final point in stroke.points.skip(1)) {
        path.lineTo(point.dx, point.dy);
      }
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(SketchPainter old) => old.controller != controller;
}

/// The drawing surface: a finger or an Apple Pencil draws strokes in the
/// controller's colour and width; pressure is ignored. The pointer is taken
/// at once so a page that scrolls does not steal the stroke.
class SketchCanvas extends StatelessWidget {
  const SketchCanvas({
    required this.controller,
    this.semanticLabel,
    super.key,
  });

  final SketchController controller;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final radii = context.appRadii;
    return Semantics(
      label: semanticLabel,
      image: true,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radii.lg),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: Border.all(color: colors.lineHairline),
            borderRadius: BorderRadius.circular(radii.lg),
          ),
          child: RawGestureDetector(
            gestures: <Type, GestureRecognizerFactory>{
              EagerGestureRecognizer:
                  GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                    EagerGestureRecognizer.new,
                    (_) {},
                  ),
            },
            child: Listener(
              behavior: HitTestBehavior.opaque,
              onPointerDown: (e) => controller.begin(e.localPosition),
              onPointerMove: (e) => controller.extend(e.localPosition),
              onPointerUp: (_) => controller.end(),
              onPointerCancel: (_) => controller.end(),
              child: CustomPaint(
                painter: SketchPainter(
                  controller,
                  paper: AppFixedColors.paper,
                ),
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
