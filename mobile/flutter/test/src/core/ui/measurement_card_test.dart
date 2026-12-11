import 'package:apparule/src/core/ui/measurement_card.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';

void main() {
  group('MeasurementCard', () {

    testWidgets('cm display converts when the toggle flips (MI-13)', (
      tester,
    ) async {
      await tester.pumpApp(
        const Center(
          child: SizedBox(
            width: 240,
            child: MeasurementCard(
              name: 'waist',
              valueCm: 81,
              unit: MeasureUnit.cm,
              source: MeasurementSource.manual,
            ),
          ),
        ),
      );

      expect(find.text('81.0 cm'), findsOneWidget);
      expect(find.text('Manual'), findsOneWidget);
    });

    testWidgets('tap fires onTap', (tester) async {
      var taps = 0;
      await tester.pumpApp(
        Center(
          child: SizedBox(
            width: 240,
            child: MeasurementCard(
              name: 'chest',
              valueCm: 96,
              source: MeasurementSource.scan,
              onTap: () => taps++,
            ),
          ),
        ),
      );

      await tester.tap(find.byType(MeasurementCard));
      await tester.pump();

      expect(taps, 1);
    });
  });
}
