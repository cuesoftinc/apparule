import 'dart:math' as math;

import 'package:apparule/src/core/ui/button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

double _luminance(Color c) {
  double channel(double v) =>
      v <= 0.03928 ? v / 12.92 : math.pow((v + 0.055) / 1.055, 2.4).toDouble();
  return 0.2126 * channel(c.r) + 0.7152 * channel(c.g) + 0.0722 * channel(c.b);
}

double _contrast(Color a, Color b) {
  final hi = math.max(_luminance(a), _luminance(b));
  final lo = math.min(_luminance(a), _luminance(b));
  return (hi + 0.05) / (lo + 0.05);
}

/// WCAG exempts disabled controls; the bar here is that the label of a
/// disabled filled button still reads against its face.
void main() {
  final colors = colorsOf(Brightness.dark);
  final grounds = <String, Color>{
    'ground': colors.bgGround,
    'surface': colors.bgSurface,
  };

  for (final kind in <ButtonKind>[ButtonKind.primary, ButtonKind.destructive]) {
    for (final entry in grounds.entries) {
      testWidgets('Dark disabled ${kind.name} label holds 3:1 on its face over '
          '${entry.key}', (tester) async {
        await pumpComponent(
          tester,
          Button(label: 'Continue', kind: kind, onPressed: null),
          brightness: Brightness.dark,
        );
        final face = tester
            .widgetList<Container>(
              find.descendant(
                of: find.byType(Button),
                matching: find.byType(Container),
              ),
            )
            .map((c) => c.decoration)
            .whereType<BoxDecoration>()
            .map((d) => d.color)
            .whereType<Color>()
            .single;
        final label = tester.widget<Text>(find.text('Continue')).style!.color!;
        final under = entry.value;
        final composited = Color.alphaBlend(face, under);

        expect(_contrast(label, composited), greaterThanOrEqualTo(3));
        // It still reads as disabled: the face is dimmed, not the enabled
        // fill.
        expect(face.a, lessThan(1));
      });
    }
  }
}
