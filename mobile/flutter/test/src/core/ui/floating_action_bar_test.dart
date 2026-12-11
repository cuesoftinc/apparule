import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/floating_action_bar.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

const Size _phone = Size(393, 852);
const Key _rows = ValueKey('rows');

double? _bodyBottomInset;

Widget _screen({VoidCallback? onSave, int rows = 40}) => AppScreen(
  title: 'Order',
  backLabel: 'Back',
  onBack: () {},
  actions: <Widget>[
    Button(label: 'Save', expand: true, onPressed: onSave ?? () {}),
    Button(
      label: 'Cancel',
      kind: ButtonKind.secondary,
      expand: true,
      onPressed: () {},
    ),
  ],
  body: Builder(
    builder: (context) {
      _bodyBottomInset = MediaQuery.paddingOf(context).bottom;
      return ListView.builder(
        key: _rows,
        padding: appScrollPadding(context, EdgeInsets.zero),
        itemCount: rows,
        itemBuilder: (context, i) =>
            SizedBox(height: 80, child: Text('row $i')),
      );
    },
  ),
);

Rect _bar(WidgetTester tester) =>
    tester.getRect(find.byType(FloatingActionBar));

void main() {
  for (final platform in <TargetPlatform>[
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    group(platform.name, () {
      testWidgets('the bar floats over the body, which runs full height', (
        tester,
      ) async {
        await pumpComponent(
          tester,
          _screen(),
          size: _phone,
          platform: platform,
        );
        await tester.pumpAndSettle();
        final list = tester.getRect(find.byKey(_rows));
        final bar = _bar(tester);
        expect(list.bottom, _phone.height, reason: 'body runs to the edge');
        expect(bar.top, lessThan(list.bottom), reason: 'bar is over the body');
        expect(
          _phone.height - bar.bottom,
          greaterThanOrEqualTo(AppLayoutTokens.barBottom),
          reason: 'bar sits above the bottom edge',
        );
        expect(bar.left, AppLayoutTokens.barMargin);
        expect(bar.right, _phone.width - AppLayoutTokens.barMargin);
        expect(find.text('row 0'), findsOneWidget);
      });

      testWidgets('the bottom inset reaches the body and the last row clears '
          'the bar', (tester) async {
        await pumpComponent(
          tester,
          _screen(rows: 12),
          size: _phone,
          platform: platform,
        );
        await tester.pumpAndSettle();
        final bar = _bar(tester);
        expect(
          _bodyBottomInset,
          greaterThanOrEqualTo(bar.height + AppLayoutTokens.barBottom),
        );
        await tester.drag(find.byKey(_rows), const Offset(0, -3000));
        await tester.pumpAndSettle();
        final last = tester.getRect(find.text('row 11'));
        expect(last.bottom, lessThanOrEqualTo(bar.top));
      });

      testWidgets('the bar rides on the keyboard', (tester) async {
        await pumpComponent(
          tester,
          _screen(),
          size: _phone,
          platform: platform,
        );
        tester.view.viewInsets = const FakeViewPadding(bottom: 300);
        addTearDown(tester.view.resetViewInsets);
        await tester.pump();
        await tester.pump();
        final bar = _bar(tester);
        expect(
          _phone.height - 300 - bar.bottom,
          AppLayoutTokens.barBottom,
          reason: 'the bar rests barBottom above the keyboard',
        );
        final list = tester.getRect(find.byKey(_rows));
        expect(list.bottom, _phone.height - 300, reason: 'body ends at it');
      });

      testWidgets('every button is a 48 dp target, in reading order', (
        tester,
      ) async {
        var saves = 0;
        await pumpComponent(
          tester,
          _screen(onSave: () => saves++),
          size: _phone,
          platform: platform,
        );
        final save = tester.getRect(find.widgetWithText(Button, 'Save'));
        final cancel = tester.getRect(find.widgetWithText(Button, 'Cancel'));
        expect(save.height, greaterThanOrEqualTo(AppLayoutTokens.touchTarget));
        expect(
          cancel.height,
          greaterThanOrEqualTo(AppLayoutTokens.touchTarget),
        );
        expect(save.bottom, lessThanOrEqualTo(cancel.top));
        // The slot's edge, outside the 44 dp face, still taps.
        await tester.tapAt(Offset(save.center.dx, save.top + 1));
        expect(saves, 1);
      });
    });
  }

  testWidgets('a list that does not pad for the bar ends above it', (
    tester,
  ) async {
    await pumpComponent(
      tester,
      AppScreen(
        title: 'Order',
        backLabel: 'Back',
        onBack: () {},
        actions: <Widget>[
          Button(label: 'Save', expand: true, onPressed: () {}),
        ],
        body: ListView.builder(
          key: _rows,
          padding: EdgeInsets.zero,
          itemCount: 40,
          itemBuilder: (context, i) =>
              SizedBox(height: 80, child: Text('row $i')),
        ),
      ),
      size: _phone,
    );
    await tester.pumpAndSettle();
    expect(
      tester.getRect(find.byKey(_rows)).bottom,
      lessThanOrEqualTo(_bar(tester).top),
    );
  });

  testWidgets('the group puts the primary over the outline secondaries', (
    tester,
  ) async {
    await pumpComponent(
      tester,
      AppScreen(
        title: 'Order',
        backLabel: 'Back',
        onBack: () {},
        bottomBar: FloatingActionBar.group(
          primary: Button(label: 'Order', expand: true, onPressed: () {}),
          secondaries: <Button>[
            Button(
              label: 'Try On',
              kind: ButtonKind.secondary,
              expand: true,
              onPressed: () {},
            ),
            Button(
              label: 'Share',
              kind: ButtonKind.secondary,
              expand: true,
              onPressed: () {},
            ),
          ],
        ),
        body: const SizedBox.expand(),
      ),
      size: _phone,
    );
    final order = tester.getRect(find.widgetWithText(Button, 'Order'));
    final tryOn = tester.getRect(find.widgetWithText(Button, 'Try On'));
    final share = tester.getRect(find.widgetWithText(Button, 'Share'));
    expect(order.bottom, lessThanOrEqualTo(tryOn.top));
    expect(tryOn.top, share.top);
    expect(tryOn.right, lessThanOrEqualTo(share.left));
    expect(tryOn.height, greaterThanOrEqualTo(AppLayoutTokens.touchTarget));
  });
}
