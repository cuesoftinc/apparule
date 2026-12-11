import 'package:apparule/src/core/theme/tokens/type_tokens.dart';
import 'package:apparule/src/core/ui/stat.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  group('AppStat', () {
    for (final brightness in Brightness.values) {
      testWidgets('secondary label over a Measure figure '
          '(${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          const AppStat(label: 'Height', value: '5 ft 7 in'),
          brightness: brightness,
        );
        final label = tester.widget<Text>(find.text('Height'));
        final value = tester.widget<Text>(find.text('5 ft 7 in'));
        expect(label.style!.color, colors.textSecondary);
        expect(label.style!.fontSize, AppTypeTokens.caption.fontSize);
        expect(value.style!.color, colors.textPrimary);
        expect(value.style!.fontSize, AppTypeTokens.measureFigure.fontSize);
        expect(value.style!.fontFamily, 'Space Grotesk');
        expect(
          tester.getTopLeft(find.text('Height')).dy,
          lessThan(tester.getTopLeft(find.text('5 ft 7 in')).dy),
        );
      });
    }
  });
}
