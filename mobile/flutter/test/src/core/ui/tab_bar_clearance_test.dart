import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/measurements/presentation/measure_tab_screen.dart';
import 'package:apparule/src/routing/route_chrome.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../helpers/boot_app.dart';
import '../../adaptive/adaptive_helpers.dart';

/// Every tab root's scrollers end clear of the floating tab bar: scrolled to
/// the end, no text or picture of the page sits under the bar, on iOS and
/// Android, with and without a home indicator.
void main() {
  final roots = <String>[
    for (final entry in routeChrome.entries)
      if (entry.value == RouteChrome.tabRoot) entry.key,
  ];

  for (final platform in <TargetPlatform>[
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    for (final bottomInset in <double>[34, 0]) {
      for (final location in roots) {
        testWidgets(
          'the last content of $location clears the tab bar '
          '(${platform.name}, inset $bottomInset)',
          (tester) async {
            debugDefaultTargetPlatformOverride = platform;
            addTearDown(() => debugDefaultTargetPlatformOverride = null);
            useWindow(tester, const Size(402, 874));
            // useWindow draws at one pixel per dp.
            tester.view.padding = FakeViewPadding(
              top: 62,
              bottom: bottomInset,
            );
            addTearDown(tester.view.resetPadding);
            await pumpBootedApp(
              tester,
              authRepository: AuthRepositoryFake(
                initialSession: AuthRepositoryFake.seedSession,
              ),
              preferences: <String, Object>{'capture_guide_seen': true},
              overrides: <Override>[
                measureBodySurfaceProvider.overrideWithValue(
                  (context, spec) => const SizedBox.expand(),
                ),
              ],
              settle: false,
            );
            await _settle(tester);
            routerOf(tester).go(location);
            await _settle(tester);

            final barTop = _barTop(tester);
            final under = <String>[];
            var checked = 0;
            for (final scroller in _verticalScrollers(tester)) {
              checked++;
              final position = scroller.position;
              // A list that loads more near its end is followed to the new end.
              for (var i = 0; i < 6; i++) {
                position.jumpTo(position.maxScrollExtent);
                await _settle(tester);
                if (position.pixels >= position.maxScrollExtent) break;
              }
              under.addAll(_contentUnder(scroller, barTop));
            }
            // The feeds always scroll over the fakes; the walk must reach them.
            if (location == '/' || location == '/discover') {
              expect(checked, greaterThan(0), reason: location);
            }
            if (checked == 0) {
              markTestSkipped('$location has nothing to scroll over the fakes');
              debugDefaultTargetPlatformOverride = null;
              return;
            }
            expect(
              under,
              isEmpty,
              reason: '$location draws content under the tab bar',
            );
            debugDefaultTargetPlatformOverride = null;
          },
        );
      }
    }
  }
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
  tester.takeException();
}

/// The top of the bar's visible pill: the highest painted box in the bar.
double _barTop(WidgetTester tester) {
  final bar = find.byType(AppTabBar).hitTestable();
  expect(bar, findsOneWidget);
  var top = double.infinity;
  for (final element
      in find
          .descendant(of: bar, matching: find.byType(Semantics))
          .evaluate()) {
    final box = element.renderObject;
    if (box is RenderBox && box.hasSize && box.size.height > 0) {
      final rect = box.localToGlobal(Offset.zero) & box.size;
      if (rect.top < top) top = rect.top;
    }
  }
  if (top == double.infinity) top = tester.getRect(bar).top;
  return top;
}

Iterable<ScrollableState> _verticalScrollers(WidgetTester tester) => find
    .byType(Scrollable)
    .hitTestable()
    .evaluate()
    .map((e) => (e as StatefulElement).state as ScrollableState)
    .where(
      (s) =>
          s.position.axis == Axis.vertical &&
          s.position.hasContentDimensions &&
          s.position.maxScrollExtent > 0,
    )
    .toSet();

/// The text, pictures and filled shapes (a loading skeleton, a card) of
/// [scroller] that end below [barTop]. A pager of full-page media (Reels)
/// draws its media under the bar by design; only its words must clear it.
List<String> _contentUnder(ScrollableState scroller, double barTop) {
  final found = <String>[];
  final paged = scroller.position.copyWith() is PageMetrics;
  final viewport = scroller.context.findRenderObject()! as RenderBox;
  final view = viewport.localToGlobal(Offset.zero) & viewport.size;
  void visit(RenderObject object) {
    if (object is RenderBox &&
        object.hasSize &&
        (object is RenderParagraph ||
            (!paged &&
                (object is RenderImage || object is RenderDecoratedBox))) &&
        object.attached) {
      final rect = object.localToGlobal(Offset.zero) & object.size;
      final shown = rect.intersect(view);
      // A picture or fill as tall as the page (a Reel, the page's ground) is
      // drawn under the bar by design; its words and controls still clear it.
      final ground =
          object is! RenderParagraph && shown.height >= view.height * 0.9;
      if (!ground &&
          !shown.isEmpty &&
          shown.height > 1 &&
          shown.bottom > barTop + 0.5) {
        found.add(
          object is RenderParagraph
              ? '"${object.text.toPlainText()}" ends at ${shown.bottom}, '
                    'bar at $barTop'
              : '${object.runtimeType} ends at ${shown.bottom}, bar at $barTop',
        );
      }
    }
    object.visitChildren(visit);
  }

  viewport.visitChildren(visit);
  return found;
}
