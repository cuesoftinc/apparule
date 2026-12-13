import 'package:apparule/src/features/sketch/presentation/sketch_canvas.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

void main() {
  group('SketchController', () {
    test('a stroke has the colour and width it was drawn with', () {
      final sketch = SketchController()
        ..setColour(const Color(0xFFD9A7A8))
        ..setWidth(8)
        ..begin(const Offset(1, 1))
        ..extend(const Offset(5, 5))
        ..end();
      expect(sketch.strokes.single.colour, const Color(0xFFD9A7A8));
      expect(sketch.strokes.single.width, 8);
      expect(sketch.strokes.single.points, hasLength(2));
      expect(sketch.isEmpty, isFalse);
    });

    test('undo takes the last stroke, clear takes all', () {
      final sketch = SketchController()
        ..begin(Offset.zero)
        ..end()
        ..begin(const Offset(3, 3))
        ..end();
      expect(sketch.strokes, hasLength(2));
      sketch.undo();
      expect(sketch.strokes, hasLength(1));
      expect(sketch.canUndo, isTrue);
      sketch.clear();
      expect(sketch.isEmpty, isTrue);
      expect(sketch.canUndo, isFalse);
    });
  });

  testWidgets('a finger drags a stroke onto the canvas', (tester) async {
    final sketch = SketchController();
    await tester.pumpApp(
      Center(
        child: SizedBox(
          width: 200,
          height: 250,
          child: SketchCanvas(controller: sketch),
        ),
      ),
    );
    final gesture = await tester.startGesture(const Offset(300, 300));
    await gesture.moveBy(const Offset(30, 10));
    await gesture.moveBy(const Offset(30, 10));
    await gesture.up();
    await tester.pump();
    expect(sketch.strokes, hasLength(1));
    expect(sketch.strokes.single.points.length, greaterThan(2));
  });

  testWidgets('the sketch encodes to a PNG on white paper', (tester) async {
    final sketch = SketchController()
      ..begin(const Offset(10, 10))
      ..extend(const Offset(90, 120))
      ..end();
    final png = await tester.runAsync(
      () => sketch.toPng(const Size(100, 125), pixelRatio: 1),
    );
    expect(png, isNotNull);
    expect(png!.sublist(0, 8), <int>[137, 80, 78, 71, 13, 10, 26, 10]);
    expect(png.length, greaterThan(80));
  });
}
