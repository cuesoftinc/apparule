import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

const Size _phone = Size(393, 852);
const Key _rows = ValueKey('rows');

Widget _list() => Builder(
  builder: (context) => ListView.builder(
    key: _rows,
    padding: appScrollPadding(context, EdgeInsets.zero),
    itemCount: 60,
    itemBuilder: (context, i) => SizedBox(height: 80, child: Text('row $i')),
  ),
);

Widget _screen(
  Widget body, {
  bool hide = true,
  bool surface = false,
  Color? background,
}) => AppScreen(
  heading: 'Runways',
  backLabel: 'Back',
  onBack: () {},
  hideHeaderOnScroll: hide,
  surface: surface,
  background: background,
  body: body,
);

double _headerTop(WidgetTester tester) =>
    tester.getTopLeft(find.text('Runways')).dy;

Future<void> _drag(WidgetTester tester, double dy) async {
  await tester.drag(find.byKey(_rows), Offset(0, dy));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the header hides on scroll down and returns on scroll up', (
    tester,
  ) async {
    await pumpComponent(tester, _screen(_list()), size: _phone);
    await tester.pumpAndSettle();
    final shown = _headerTop(tester);
    expect(shown, greaterThan(0));

    await _drag(tester, -400);
    expect(_headerTop(tester), lessThan(0), reason: 'hidden, scrolled down');

    await _drag(tester, 120);
    expect(_headerTop(tester), shown, reason: 'back on scroll up');
    expect(find.bySemanticsLabel('Back'), findsOneWidget);
  });

  testWidgets('the header is always shown at the top of the list', (
    tester,
  ) async {
    await pumpComponent(tester, _screen(_list()), size: _phone);
    await tester.pumpAndSettle();
    final shown = _headerTop(tester);
    await _drag(tester, -400);
    expect(_headerTop(tester), lessThan(0));
    await _drag(tester, 5000);
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    expect(position.pixels, 0);
    expect(_headerTop(tester), shown);
  });

  testWidgets('the list runs under the header with its height as top inset', (
    tester,
  ) async {
    await pumpComponent(tester, _screen(_list()), size: _phone);
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(find.byKey(_rows)).dy,
      tester.getTopLeft(find.byType(AppScreen)).dy,
      reason: 'the list starts at the top, under the header',
    );
    expect(
      tester.getTopLeft(find.text('row 0')).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text('Runways')).dy),
      reason: 'the first row rests below the header',
    );
  });

  testWidgets('a body that is not a scroller never hides the header', (
    tester,
  ) async {
    await pumpComponent(
      tester,
      _screen(const Column(children: <Widget>[Text('Name'), Text('Email')])),
      size: _phone,
    );
    await tester.pumpAndSettle();
    final shown = _headerTop(tester);
    await tester.drag(find.text('Name'), const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(_headerTop(tester), shown);
    expect(
      tester.getTopLeft(find.text('Name')).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text('Runways')).dy),
      reason: 'the form sits under the docked header',
    );
  });

  testWidgets('a list under a row of chips keeps the header docked', (
    tester,
  ) async {
    await pumpComponent(
      tester,
      _screen(
        Column(
          children: <Widget>[
            const Text('Chips'),
            Expanded(child: _list()),
          ],
        ),
      ),
      size: _phone,
    );
    await tester.pumpAndSettle();
    final shown = _headerTop(tester);
    await _drag(tester, -400);
    expect(_headerTop(tester), shown);
  });

  testWidgets('a list that does not pad for the header keeps it docked', (
    tester,
  ) async {
    await pumpComponent(
      tester,
      _screen(
        ListView.builder(
          key: _rows,
          padding: EdgeInsets.zero,
          itemCount: 60,
          itemBuilder: (context, i) =>
              SizedBox(height: 80, child: Text('row $i')),
        ),
      ),
      size: _phone,
    );
    await tester.pumpAndSettle();
    final shown = _headerTop(tester);
    await _drag(tester, -400);
    expect(_headerTop(tester), shown);
    expect(
      tester.getTopLeft(find.byKey(_rows)).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(find.text('Runways')).dy),
    );
  });

  testWidgets('a list that fits keeps the header docked', (tester) async {
    await pumpComponent(
      tester,
      _screen(
        Builder(
          builder: (context) => ListView(
            key: _rows,
            padding: appScrollPadding(context, EdgeInsets.zero),
            children: const <Widget>[Text('row 0'), Text('row 1')],
          ),
        ),
      ),
      size: _phone,
    );
    await tester.pumpAndSettle();
    final shown = _headerTop(tester);
    await _drag(tester, -400);
    expect(_headerTop(tester), shown);
  });

  testWidgets('hideHeaderOnScroll false keeps the header fixed', (
    tester,
  ) async {
    await pumpComponent(tester, _screen(_list(), hide: false), size: _phone);
    await tester.pumpAndSettle();
    final shown = _headerTop(tester);
    await _drag(tester, -400);
    expect(_headerTop(tester), shown);
  });

  testWidgets('a back inside a detail pane is left to the pane', (
    tester,
  ) async {
    await pumpComponent(
      tester,
      PaneBack(onBack: () {}, child: _screen(const Text('Body'))),
      size: _phone,
    );
    expect(find.byIcon(AppIcons.arrowBack), findsNothing);
    expect(find.byIcon(AppIcons.chevronLeft), findsNothing);
  });

  testWidgets('surface and background set the ground', (tester) async {
    await pumpComponent(
      tester,
      _screen(const Text('Body'), surface: true),
      size: _phone,
    );
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      colorsOf(Brightness.light).bgSurface,
    );
    await pumpComponent(
      tester,
      _screen(const Text('Body'), background: const Color(0xFF123456)),
      size: _phone,
    );
    expect(
      tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
      const Color(0xFF123456),
    );
  });

  testWidgets('nothing is drawn over the body: no fade, no blur', (
    tester,
  ) async {
    await pumpComponent(tester, _screen(_list()), size: _phone);
    await tester.pumpAndSettle();
    expect(
      find.ancestor(of: find.byKey(_rows), matching: find.byType(ShaderMask)),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(AppScreen),
        matching: find.byType(BackdropFilter),
      ),
      findsNothing,
    );
  });

  test('page rhythm comes from the layout tokens', () {
    expect(AppLayoutTokens.pageMargin, 20);
    expect(AppLayoutTokens.itemGap, 12);
    expect(AppLayoutTokens.sectionGap, 32);
  });
}
