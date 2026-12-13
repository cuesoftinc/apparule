import 'package:apparule/src/core/ui/adaptive/split_panes.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

/// The iPad panes are two scaffolds side by side, and one messenger draws a
/// toast in every scaffold it holds: "You unblocked @x" on Blocked Accounts
/// beside Settings once showed twice. A toast shows once, in the pane that
/// raised it, from either pane.
void main() {
  Future<void> pumpPanes(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1133, 744);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    Widget pane(String name) => Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: TextButton(
            onPressed: () => showAppToast(context, 'toast from $name'),
            child: Text('raise in $name'),
          ),
        ),
      ),
    );
    await tester.pumpApp(
      SplitPanes(
        primaryWidth: (width) => 389,
        primary: pane('list'),
        secondary: pane('detail'),
      ),
      reducedMotion: true,
    );
  }

  testWidgets('a toast raised in the detail pane shows once', (tester) async {
    await pumpPanes(tester);
    await tester.tap(find.text('raise in detail'));
    await tester.pumpAndSettle();
    expect(find.text('toast from detail'), findsOneWidget);
  });

  testWidgets('a toast raised in the list pane shows once', (tester) async {
    await pumpPanes(tester);
    await tester.tap(find.text('raise in list'));
    await tester.pumpAndSettle();
    expect(find.text('toast from list'), findsOneWidget);
  });
}
