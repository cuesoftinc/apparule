import 'package:apparule/src/core/ui/sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';
import '../../adaptive/adaptive_helpers.dart';

void main() {
  group('Sheet', () {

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
