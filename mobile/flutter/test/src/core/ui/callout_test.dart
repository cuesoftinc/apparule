import 'package:apparule/src/core/ui/callout.dart';
import 'package:apparule/src/core/ui/fit_readout.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

RenderObject _paintOf(WidgetTester tester, Type type) => tester.renderObject(
  find
      .descendant(of: find.byType(type), matching: find.byType(CustomPaint))
      .first,
);

void main() {
  group('AppLeader', () {
    for (final brightness in Brightness.values) {
      testWidgets('draws a 1 px elbow in the accent (${brightness.name})', (
        tester,
      ) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          const SizedBox(
            width: 120,
            height: 60,
            child: AppLeader(
              points: <Offset>[
                Offset(0.5, 32),
                Offset(0.5, 0.5),
                Offset(99, 0.5),
              ],
            ),
          ),
          brightness: brightness,
        );
        final painter = _paintOf(tester, AppLeader);
        expect(
          painter,
          paints..path(
            color: colors.accentDefault,
            style: PaintingStyle.stroke,
            strokeWidth: 1,
          ),
        );
      });
    }

    testWidgets('a colour override replaces the accent', (tester) async {
      await pumpComponent(
        tester,
        const SizedBox(
          width: 120,
          height: 60,
          child: AppLeader(
            points: <Offset>[Offset.zero, Offset(50, 0)],
            color: Color(0xFF123456),
          ),
        ),
      );
      expect(
        _paintOf(tester, AppLeader),
        paints..path(color: const Color(0xFF123456)),
      );
    });

    testWidgets('ignores pointers', (tester) async {
      await pumpComponent(
        tester,
        const SizedBox(
          width: 120,
          height: 60,
          child: AppLeader(points: <Offset>[Offset.zero, Offset(50, 0)]),
        ),
      );
      expect(
        find.descendant(
          of: find.byType(AppLeader),
          matching: find.byType(IgnorePointer),
        ),
        findsWidgets,
      );
    });
  });

  group('AppFitRing', () {
    for (final brightness in Brightness.values) {
      testWidgets('Fits is a 1.5 px green ellipse (${brightness.name})', (
        tester,
      ) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          const SizedBox(
            width: 150,
            height: 330,
            child: AppFitRing(bounds: Rect.fromLTWH(42, 96, 66, 10.5)),
          ),
          brightness: brightness,
        );
        expect(
          _paintOf(tester, AppFitRing),
          paints..path(
            color: colors.stateFits,
            style: PaintingStyle.stroke,
            strokeWidth: 1.5,
          ),
        );
      });

      testWidgets('Tight tints a disc behind an orange ring '
          '(${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          const SizedBox(
            width: 150,
            height: 330,
            child: AppFitRing(
              bounds: Rect.fromLTWH(39.75, 178.5, 70.5, 10.5),
              fit: AppFit.tight,
              tinted: true,
            ),
          ),
          brightness: brightness,
        );
        expect(
          _paintOf(tester, AppFitRing),
          paints
            ..path(color: colors.stateTightTint.withValues(alpha: 0.8))
            ..path(color: colors.stateTight, strokeWidth: 1.5),
        );
      });
    }
  });

  group('AppTurntable', () {
    testWidgets('is a 170 x 20 ellipse with a 2 px strong line', (
      tester,
    ) async {
      await pumpComponent(tester, const AppTurntable());
      expect(tester.getSize(find.byType(AppTurntable)), const Size(170, 20));
      final box = tester.widget<DecoratedBox>(
        find.descendant(
          of: find.byType(AppTurntable),
          matching: find.byType(DecoratedBox),
        ),
      );
      final shape = (box.decoration as ShapeDecoration).shape as OvalBorder;
      expect(shape.side.width, 2);
      expect(shape.side.color, colorsOf(Brightness.light).lineStrong);
    });
  });
}
