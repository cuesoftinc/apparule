import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/app_shell.dart';
import 'package:apparule/src/core/ui/bar_scroll.dart';
import 'package:apparule/src/core/ui/floating_glass.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/slow_drag.dart';

/// A tab screen: a top bar over a list that reports into the shell's scope.
class _Page extends StatelessWidget {
  const _Page(this.tab);

  final AppTab tab;

  @override
  Widget build(BuildContext context) => Scaffold(
    // Measure has no top bar: its plain list still drives the tab bar.
    body: tab == AppTab.measure
        ? ListView.builder(
            key: ValueKey('list ${tab.name}'),
            itemCount: 60,
            itemBuilder: (context, i) =>
                SizedBox(height: 80, child: Text('$i')),
          )
        : TopBarHost(
            ground: AppTheme.light().scaffoldBackgroundColor,
            bar: SizedBox(key: ValueKey('bar ${tab.name}'), height: 56),
            body: ListView.builder(
              key: ValueKey('list ${tab.name}'),
              itemCount: 60,
              itemBuilder: (context, i) =>
                  SizedBox(height: 80, child: Text('$i')),
            ),
          ),
  );
}

Future<void> _pump(
  WidgetTester tester, {
  Size size = const Size(393, 852),
  TargetPlatform platform = TargetPlatform.iOS,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = GoRouter(
    initialLocation: '/home',
    routes: <RouteBase>[
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => AppShell(
          navigationShell: shell,
          platform: platform == TargetPlatform.iOS
              ? AppPlatform.ios
              : AppPlatform.android,
        ),
        branches: <StatefulShellBranch>[
          for (final tab in AppTab.values)
            StatefulShellBranch(
              routes: <RouteBase>[
                GoRoute(
                  path: '/${tab.name}',
                  builder: (context, state) => _Page(tab),
                ),
              ],
            ),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    MaterialApp.router(
      routerConfig: router,
      theme: AppTheme.light().copyWith(platform: platform),
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
    ),
  );
  await tester.pumpAndSettle();
}

double _pillWidth(WidgetTester tester) =>
    tester.getSize(find.byType(FloatingGlass)).width;

double _topBarOpacity(WidgetTester tester, AppTab tab) => tester
    .widget<Opacity>(
      find
          .ancestor(
            of: find.byKey(ValueKey('bar ${tab.name}')),
            matching: find.byType(Opacity),
          )
          .first,
    )
    .opacity;

Future<void> _scroll(WidgetTester tester, AppTab tab, double dy) async {
  await slowDrag(tester, find.byKey(ValueKey('list ${tab.name}')), dy);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the phone shell draws one tab bar at the rest offset', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.byType(AppTabBar), findsOneWidget);
    expect(find.byType(FloatingGlass), findsOneWidget);
    final rect = tester.getRect(find.byType(FloatingGlass));
    expect(
      852 - rect.bottom,
      floatingBarRestOffset(tester.element(find.byType(AppTabBar))),
    );
    expect(rect.height, AppLayoutTokens.barHeight);
  });

  testWidgets('the side rail replaces the tab bar from medium up', (
    tester,
  ) async {
    await _pump(tester, size: const Size(834, 1194));
    expect(find.byType(FloatingGlass), findsNothing);
    for (final tab in AppTab.values) {
      expect(find.bySemanticsLabel(tab.label(_en)), findsNothing);
    }
  });

  testWidgets('one scroller hides the top bar and tightens the iOS tab bar', (
    tester,
  ) async {
    await _pump(tester);
    final full = _pillWidth(tester);
    expect(_topBarOpacity(tester, AppTab.home), 1);
    await _scroll(tester, AppTab.home, 300);
    expect(_topBarOpacity(tester, AppTab.home), 0);
    expect(_pillWidth(tester), lessThan(full));
    await _scroll(tester, AppTab.home, -120);
    expect(_topBarOpacity(tester, AppTab.home), 1);
    expect(_pillWidth(tester), full);
  });

  testWidgets('the Android pill hides nothing but the top bar', (tester) async {
    await _pump(tester, platform: TargetPlatform.android);
    final full = _pillWidth(tester);
    await _scroll(tester, AppTab.home, 300);
    expect(_topBarOpacity(tester, AppTab.home), 0);
    expect(_pillWidth(tester), full);
  });

  testWidgets(
    'changing tab shows both bars again; Reels and Measure tighten too',
    (
      tester,
    ) async {
      await _pump(tester);
      final full = _pillWidth(tester);
      await _scroll(tester, AppTab.home, 300);
      expect(_pillWidth(tester), lessThan(full));
      await tester.tap(find.bySemanticsLabel(AppTab.discover.label(_en)));
      await tester.pumpAndSettle();
      expect(_pillWidth(tester), full);
      await _scroll(tester, AppTab.discover, 300);
      expect(_topBarOpacity(tester, AppTab.discover), 0);

      await tester.tap(find.bySemanticsLabel(AppTab.measure.label(_en)));
      await tester.pumpAndSettle();
      expect(_pillWidth(tester), full);
      await _scroll(tester, AppTab.measure, 300);
      expect(_pillWidth(tester), lessThan(full));

      await tester.tap(find.bySemanticsLabel(AppTab.reels.label(_en)));
      await tester.pumpAndSettle();
      expect(_pillWidth(tester), full);
      await _scroll(tester, AppTab.reels, 300);
      expect(_pillWidth(tester), lessThan(full));
    },
  );

  testWidgets('reduced motion tightens the tab bar with no nudge', (
    tester,
  ) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _pump(tester);
    final full = _pillWidth(tester);
    // One frame after the drag it is already tight: a jump, no animation.
    await slowDrag(tester, find.byKey(const ValueKey('list home')), 40);
    await tester.pump();
    expect(
      _pillWidth(tester),
      closeTo(full * AppScrollTokens.shrinkWidthScale, 0.01),
    );
  });
}

final AppLocalizations _en = lookupAppLocalizations(const Locale('en'));
