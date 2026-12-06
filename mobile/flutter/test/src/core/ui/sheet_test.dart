import 'package:apparule/src/core/ui/sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';
import '../../adaptive/adaptive_helpers.dart';

void main() {
  group('Sheet', () {
    testWidgets('renders the centred title and a named close control', (
      tester,
    ) async {
      useWindow(tester, const Size(390, 844));
      var closes = 0;
      await tester.pumpApp(
        Sheet(
          title: 'Report Post',
          onClose: () => closes++,
          child: const Text('Body'),
        ),
      );

      expect(find.text('Report Post'), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Close'));
      await tester.pump();

      expect(closes, 1);
    });

    testWidgets('stepper header renders the MI-10 caption', (tester) async {
      await tester.pumpApp(
        const Sheet(
          title: 'Request outfit',
          stepper: SheetStepper(
            steps: <String>['Measurements', 'Notes & budget', 'Review'],
            current: 1,
          ),
          child: Text('Body'),
        ),
      );

      expect(find.text('Step 2 of 3 · Notes & budget'), findsOneWidget);
    });

    testWidgets('Sheet.show presents and Close dismisses', (tester) async {
      useWindow(tester, const Size(390, 844));
      await tester.pumpApp(
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: ElevatedButton(
                onPressed: () => Sheet.show<void>(
                  context,
                  title: 'Report Post',
                  child: const Text('Body'),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.byType(Sheet), findsOneWidget);

      await tester.tap(find.bySemanticsLabel('Close'));
      await tester.pumpAndSettle();
      expect(find.byType(Sheet), findsNothing);
    });
  });
}
