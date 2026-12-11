import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/floating_action_bar.dart';
import 'package:apparule/src/features/body/presentation/fit_screen_frame.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_fit_screen.dart';

const Key _last = Key('last-child');

/// A bar content that measures its room (the order row does), which the old
/// fill-remaining sliver could not size.
Widget _bar() => LayoutBuilder(
  builder: (context, box) =>
      Button(label: 'Order', expand: true, onPressed: () {}),
);

Widget _frame({required int rows, Widget? bottom}) => FitScreenFrame(
  header: const SizedBox(height: 56),
  bottom: bottom,
  children: <Widget>[
    for (var i = 0; i < rows; i++)
      SizedBox(key: i == rows - 1 ? _last : null, height: 80),
  ],
);

void main() {
  for (final platform in <TargetPlatform>[
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    testWidgets('$platform: the bottom row floats in the shared action bar, '
        'a measuring row draws and the last child clears it', (tester) async {
      await pumpFitScreen(
        tester,
        _frame(rows: 20, bottom: _bar()),
        brightness: Brightness.light,
        platform: platform,
      );
      expect(tester.takeException(), isNull);
      expect(
        find.descendant(
          of: find.byType(FloatingActionBar),
          matching: find.text('Order'),
        ),
        findsOneWidget,
      );

      await tester.drag(find.byType(Scrollable).first, const Offset(0, -5000));
      await tester.pumpAndSettle();
      final bar = tester.getRect(find.byType(FloatingActionBar));
      final last = tester.getRect(find.byKey(_last));
      expect(last.bottom, lessThanOrEqualTo(bar.top));
      expect(bar.bottom, lessThan(tester.view.physicalSize.height));
    });
  }

  testWidgets('content shorter than the page fills it and still clears the '
      'bar', (tester) async {
    await pumpFitScreen(
      tester,
      _frame(rows: 2, bottom: _bar()),
      brightness: Brightness.dark,
      platform: TargetPlatform.iOS,
    );
    expect(tester.takeException(), isNull);
    final bar = tester.getRect(find.byType(FloatingActionBar));
    expect(tester.getRect(find.byKey(_last)).bottom, lessThan(bar.top));
  });

  testWidgets('no bottom draws no bar', (tester) async {
    await pumpFitScreen(
      tester,
      _frame(rows: 3),
      brightness: Brightness.light,
      platform: TargetPlatform.iOS,
    );
    expect(find.byType(FloatingActionBar), findsNothing);
  });

  testWidgets('a wide window keeps the bar at its own width, centred', (
    tester,
  ) async {
    await pumpFitScreen(
      tester,
      _frame(rows: 3, bottom: _bar()),
      brightness: Brightness.light,
      platform: TargetPlatform.iOS,
      size: const Size(834, 1112),
    );
    final bar = tester.getRect(find.byType(FloatingActionBar));
    expect(bar.width, lessThanOrEqualTo(FitScreenFrame.wideBarWidth));
    expect(bar.center.dx, closeTo(834 / 2, 1));
  });
}
