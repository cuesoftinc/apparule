import 'package:apparule/src/core/ui/step_indicator.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

Widget _steps(int step) => SizedBox(
  width: 353,
  child: AppStepIndicator(step: step, label: 'Step $step of 2 · Front Photo'),
);

void main() {
  group('AppStepIndicator', () {
    for (final brightness in Brightness.values) {
      for (final step in <int>[1, 2]) {
        testWidgets('Step=$step fills $step of 2 segments '
            '(${brightness.name})', (tester) async {
          final colors = colorsOf(brightness);
          await pumpComponent(tester, _steps(step), brightness: brightness);
          final segments = tester
              .widgetList<Container>(find.byType(Container))
              .map((c) => (c.decoration as BoxDecoration?)?.color)
              .whereType<Color>()
              .toList();
          expect(
            segments.where((c) => c == colors.accentDefault),
            hasLength(step),
          );
          expect(
            segments.where((c) => c == colors.lineHairline),
            hasLength(2 - step),
          );
          expect(
            tester
                .widget<Text>(find.text('Step $step of 2 · Front Photo'))
                .style!
                .color,
            colors.textSecondary,
          );
        });
      }
    }

    testWidgets('segments are 3 px high', (tester) async {
      await pumpComponent(tester, _steps(1));
      final heights = tester
          .widgetList<Container>(find.byType(Container))
          .where((c) => c.decoration is BoxDecoration)
          .map((c) => c.constraints?.maxHeight);
      expect(heights, everyElement(3));
    });

    testWidgets('announces the label and progress', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpComponent(tester, _steps(2));
      expect(
        find.bySemanticsLabel('Step 2 of 2 · Front Photo'),
        findsOneWidget,
      );
      handle.dispose();
    });
  });
}
