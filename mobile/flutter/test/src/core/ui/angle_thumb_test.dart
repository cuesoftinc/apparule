import 'package:apparule/src/core/ui/angle_thumb.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  group('AppAngleThumb', () {
    for (final brightness in Brightness.values) {
      testWidgets('48 px frame on a raised fill with a caption '
          '(${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          const AppAngleThumb(label: 'Side'),
          brightness: brightness,
        );
        expect(tester.getSize(find.byType(AppAngleThumb)).width, 48);
        expect(fillOf(colors.bgRaised), findsOneWidget);
        expect(
          tester.widget<Text>(find.text('Side')).style!.color,
          colors.textSecondary,
        );
        final frame = tester.getSize(fillOf(colors.bgRaised));
        expect(frame, const Size(48, 69));
      });
    }
  });
}
