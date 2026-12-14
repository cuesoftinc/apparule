import 'package:apparule/src/core/ui/stop_sheet.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';
import '../../adaptive/adaptive_helpers.dart';

void main() {
  // The Measure "Your Measurements" peek sheet is in the page, not modal: it
  // fills the page's stack (Positioned.fill), so the page above its peek
  // must still take taps.
  testWidgets('the page above a peeking stop sheet still takes taps', (
    tester,
  ) async {
    useWindow(tester, const Size(390, 844));
    final controller = AppStopSheetController();
    addTearDown(controller.dispose);
    var taps = 0;
    await tester.pumpApp(
      Scaffold(
        body: Stack(
          children: <Widget>[
            Positioned(
              top: 120,
              left: 0,
              right: 0,
              child: Center(
                child: TextButton(
                  onPressed: () => taps++,
                  child: const Text('Behind'),
                ),
              ),
            ),
            Positioned.fill(
              child: AppStopSheet(
                controller: controller,
                peekHeight: 200,
                halfHeight: 420,
                fullHeight: 760,
                headerHeight: 64,
                header: (context, stop) => const Text('Your Measurements'),
                slivers: const <Widget>[],
              ),
            ),
          ],
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.stop, SheetStop.peek);

    await tester.tap(find.text('Behind'));
    await tester.pump();
    expect(taps, 1);
    expect(controller.stop, SheetStop.peek);
  });
}
