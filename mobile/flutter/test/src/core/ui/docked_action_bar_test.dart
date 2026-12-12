import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/docked_footer.dart';
import 'package:apparule/src/core/ui/floating_glass.dart';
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

Rect _bar(WidgetTester tester) => tester.getRect(find.byType(DockedActionBar));

Rect _footer(WidgetTester tester) => tester.getRect(find.byType(DockedFooter));

void main() {
  for (final platform in <TargetPlatform>[
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    group(platform.name, () {
      testWidgets('the footer docks under the body on an opaque ground', (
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
        final footer = _footer(tester);
        final bar = _bar(tester);
        expect(footer.bottom, _phone.height, reason: 'footer fills the edge');
        expect(list.bottom, footer.top, reason: 'body ends where it starts');
        expect(footer.left, 0);
        expect(footer.right, _phone.width);
        expect(bar.left, AppLayoutTokens.barMargin);
        expect(bar.right, _phone.width - AppLayoutTokens.barMargin);
        final decoration =
            tester
                    .widget<DecoratedBox>(
                      find
                          .descendant(
                            of: find.byType(DockedFooter),
                            matching: find.byType(DecoratedBox),
                          )
                          .first,
                    )
                    .decoration
                as BoxDecoration;
        expect(decoration.color?.a, 1, reason: 'opaque, nothing behind');
        expect(decoration.border, isNotNull, reason: 'hairline on top');
        expect(find.byType(FloatingGlass), findsNothing);
      });

      testWidgets('the last row rests above the footer', (tester) async {
        await pumpComponent(
          tester,
          _screen(rows: 12),
          size: _phone,
          platform: platform,
        );
        await tester.pumpAndSettle();
        expect(_bodyBottomInset, 0);
        await tester.drag(find.byKey(_rows), const Offset(0, -3000));
        await tester.pumpAndSettle();
        final last = tester.getRect(find.text('row 11'));
        expect(last.bottom, lessThanOrEqualTo(_footer(tester).top));
      });

      testWidgets('the footer rides on the keyboard', (tester) async {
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
        final footer = _footer(tester);
        expect(footer.bottom, _phone.height - 300);
        final list = tester.getRect(find.byKey(_rows));
        expect(list.bottom, footer.top, reason: 'body ends at the footer');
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
        bottomBar: DockedActionBar.group(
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
