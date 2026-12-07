import 'package:apparule/src/core/ui/tip.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  group('AppTip', () {
    for (final brightness in Brightness.values) {
      testWidgets('accent number then primary text (${brightness.name})', (
        tester,
      ) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          const AppTip(number: '1', text: 'Stand 2–3 m away'),
          brightness: brightness,
        );
        expect(
          tester.widget<Text>(find.text('1')).style!.color,
          colors.accentPressed,
        );
        expect(
          tester.widget<Text>(find.text('Stand 2–3 m away')).style!.color,
          colors.textPrimary,
        );
        expect(
          tester.getTopLeft(find.text('1')).dx,
          lessThan(tester.getTopLeft(find.text('Stand 2–3 m away')).dx),
        );
      });
    }

    testWidgets('a long tip wraps inside its width without overflow', (
      tester,
    ) async {
      await pumpComponent(
        tester,
        const SizedBox(
          width: 140,
          child: AppTip(
            number: '2',
            text: 'Wear fitted clothes and keep your arms slightly away',
          ),
        ),
      );
      expect(tester.takeException(), isNull);
    });
  });
}
