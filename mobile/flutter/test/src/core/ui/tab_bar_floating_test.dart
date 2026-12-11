import 'dart:math' as math;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

const Size _phone = Size(393, 852);
const double _gestureInset = 24;
const int _rows = 40;

/// The shell's scaffold: the body extends behind the bar and its scroller
/// takes the inset the scaffold hands down.
Future<void> _pumpShell(WidgetTester tester, Brightness brightness) async {
  tester.view
    ..physicalSize = _phone
    ..devicePixelRatio = 1
    ..padding = const FakeViewPadding(bottom: _gestureInset)
    ..viewPadding = const FakeViewPadding(bottom: _gestureInset);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme:
          (brightness == Brightness.dark ? AppTheme.dark() : AppTheme.light())
              .copyWith(platform: TargetPlatform.android),
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(
        extendBody: true,
        body: Builder(
          builder: (context) => ListView.builder(
            key: const ValueKey('rows'),
            padding: appScrollPadding(context, EdgeInsets.zero),
            itemCount: _rows,
            itemBuilder: (context, i) => SizedBox(
              height: 80,
              child: Text('row $i', key: ValueKey('row $i')),
            ),
          ),
        ),
        bottomNavigationBar: AppTabBar(active: AppTab.home, onSelect: (_) {}),
      ),
    ),
  );
}

Rect _pill(WidgetTester tester, Brightness brightness) {
  final colors = colorsOf(brightness);
  final pill = find.descendant(
    of: find.byType(AppTabBar),
    matching: find.byWidgetPredicate(
      (w) =>
          w is DecoratedBox &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).color == colors.bgSurface &&
          (w.decoration as BoxDecoration).boxShadow?.isNotEmpty == true,
    ),
  );
  expect(pill, findsOneWidget);
  return tester.getRect(pill);
}

void main() {
  for (final brightness in Brightness.values) {
    group('the Android tab bar floats (${brightness.name})', () {
      testWidgets('inset from the side and bottom edges, not full width', (
        tester,
      ) async {
        await _pumpShell(tester, brightness);
        final pill = _pill(tester, brightness);
        expect(pill.width, 336);
        expect(pill.height, AppLayoutTokens.barHeight);
        expect(pill.left, (_phone.width - 336) / 2);
        expect(pill.right, _phone.width - pill.left);
        // The gesture bar's top less the dip into it, never under 16.
        expect(
          pill.bottom,
          _phone.height -
              math.max(
                AppLayoutTokens.barBottom,
                _gestureInset - AppLayoutTokens.barSafeOverlap,
              ),
        );
      });

      testWidgets('content scrolls behind and around it, pill unmoved', (
        tester,
      ) async {
        await _pumpShell(tester, brightness);
        final pill = _pill(tester, brightness);
        final list = tester.getRect(find.byKey(const ValueKey('rows')));
        // The scroller runs to the screen's bottom edge, under the pill.
        expect(list.bottom, _phone.height);
        expect(pill.top, lessThan(list.bottom));
        // A row is on screen at the pill's height and at both of its sides.
        final behind = tester.getRect(find.byKey(const ValueKey('row 9')));
        expect(behind.overlaps(pill), isTrue);
        expect(behind.width, _phone.width);

        await tester.drag(
          find.byKey(const ValueKey('rows')),
          const Offset(0, -600),
        );
        await tester.pump();
        expect(_pill(tester, brightness), pill);
        await tester.drag(
          find.byKey(const ValueKey('rows')),
          const Offset(0, 300),
        );
        await tester.pump();
        expect(_pill(tester, brightness), pill);
      });

      testWidgets('the last row can be scrolled clear above the pill', (
        tester,
      ) async {
        await _pumpShell(tester, brightness);
        final pill = _pill(tester, brightness);
        await tester.fling(
          find.byKey(const ValueKey('rows')),
          const Offset(0, -20000),
          5000,
        );
        await tester.pumpAndSettle();
        final last = tester.getRect(find.byKey(const ValueKey('row 39')));
        expect(last.bottom, lessThanOrEqualTo(pill.top));
      });

      testWidgets('a narrow phone keeps 16 clear at each side', (tester) async {
        await _pumpShell(tester, brightness);
        tester.view.physicalSize = const Size(360, 780);
        await tester.pump();
        final pill = _pill(tester, brightness);
        expect(pill.left, 16);
        expect(pill.right, 360 - 16);
      });
    });
  }
}
