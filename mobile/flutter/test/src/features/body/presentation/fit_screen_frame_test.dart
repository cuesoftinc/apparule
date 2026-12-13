import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/features/body/presentation/fit_screen_frame.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_fit_screen.dart';

const Key _last = Key('last-child');

/// An action that reads its room from the window instead of measuring it
/// (the order row does), since it ends the content in a sliver that asks for
/// its intrinsic height.
Widget _bar() => Builder(
  builder: (context) => SizedBox(
    width: MediaQuery.sizeOf(context).width,
    child: Button(label: 'Order', expand: true, onPressed: () {}),
  ),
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
    testWidgets('$platform: the bottom row ends the content, is not pinned, '
        'and the last child sits before it', (tester) async {
      await pumpFitScreen(
        tester,
        _frame(rows: 20, bottom: _bar()),
        brightness: Brightness.light,
        platform: platform,
      );
      expect(tester.takeException(), isNull);
      expect(
        find.descendant(
          of: find.byType(AppEndAction),
          matching: find.text('Order'),
        ),
        findsOneWidget,
      );

      final height = tester.view.physicalSize.height;
      expect(
        tester.getRect(find.byType(AppEndAction)).top,
        greaterThanOrEqualTo(height),
        reason: 'the action is not pinned over the visible page',
      );

      await tester.drag(find.byType(Scrollable).first, const Offset(0, -5000));
      await tester.pumpAndSettle();
      final bar = tester.getRect(find.byType(AppEndAction));
      final last = tester.getRect(find.byKey(_last));
      expect(last.bottom, lessThanOrEqualTo(bar.top));
      expect(bar.bottom, lessThanOrEqualTo(height));
    });
  }

  testWidgets('content shorter than the page ends with the action right '
      'after the last child', (tester) async {
    await pumpFitScreen(
      tester,
      _frame(rows: 2, bottom: _bar()),
      brightness: Brightness.dark,
      platform: TargetPlatform.iOS,
    );
    expect(tester.takeException(), isNull);
    final bar = tester.getRect(find.byType(AppEndAction));
    expect(
      tester.getRect(find.byKey(_last)).bottom,
      lessThanOrEqualTo(bar.top),
    );
  });

  testWidgets('no bottom draws no end action', (tester) async {
    await pumpFitScreen(
      tester,
      _frame(rows: 3),
      brightness: Brightness.light,
      platform: TargetPlatform.iOS,
    );
    expect(find.byType(AppEndAction), findsNothing);
  });

  testWidgets('a wide window keeps the end action at its own width, centred', (
    tester,
  ) async {
    await pumpFitScreen(
      tester,
      _frame(rows: 3, bottom: _bar()),
      brightness: Brightness.light,
      platform: TargetPlatform.iOS,
      size: const Size(834, 1112),
    );
    final bar = tester.getRect(find.byType(Button));
    expect(bar.width, lessThanOrEqualTo(FitScreenFrame.wideBarWidth));
    expect(bar.center.dx, closeTo(834 / 2, 1));
  });
}
