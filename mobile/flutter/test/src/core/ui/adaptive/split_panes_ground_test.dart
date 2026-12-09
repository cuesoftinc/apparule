import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

/// The panes' ground runs under their insets, so a split page fills the
/// region beside the rail with no strip of the ground behind it at either
/// side (Settings in landscape once showed two uneven grey strips).
void main() {
  testWidgets('the ground fills the whole split, insets included', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1366, 1024);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    const ground = Color(0xFF123456);
    await tester.pumpApp(
      ColoredBox(
        color: const Color(0xFF888888),
        child: SplitPanes(
          ground: ground,
          primaryWidth: (width) => 389,
          primary: const SizedBox.expand(),
          secondary: const SizedBox.expand(),
        ),
      ),
      reducedMotion: true,
    );
    final split = tester.getRect(find.byType(SplitPanes));
    final fill = find
        .descendant(
          of: find.byType(SplitPanes),
          matching: find.byWidgetPredicate(
            (w) => w is ColoredBox && w.color == ground,
          ),
        )
        .first;
    expect(tester.getRect(fill), split);
  });
}
