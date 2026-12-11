import 'package:apparule/src/core/ui/capture_option_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';

void main() {
  group('CaptureOptionCard', () {

    testWidgets('manual-entry carries the tape-measure copy and taps', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpApp(
        Center(
          child: SizedBox(
            width: 340,
            child: CaptureOptionCard(
              mode: CaptureOptionMode.manualEntry,
              onTap: () => taps++,
            ),
          ),
        ),
      );

      expect(find.text('Enter manually'), findsOneWidget);
      expect(find.text('Tape-measure your key metrics'), findsOneWidget);

      await tester.tap(find.byType(CaptureOptionCard));
      await tester.pump();
      expect(taps, 1);
    });
  });
}
