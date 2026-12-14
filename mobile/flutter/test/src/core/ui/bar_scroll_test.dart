import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/bar_scroll.dart';
import 'package:apparule/src/core/ui/floating_glass.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/slow_drag.dart';

const Size _phone = Size(393, 852);
const Key _list = ValueKey('list');
const Key _bar = ValueKey('top bar');

/// Owns the one controller the way the shell does, with a tab screen's top
/// bar over a list and the tab bar under it.
class _Harness extends StatefulWidget {
  const _Harness({
    required this.platform,
    this.onMedia = false,
    this.scoped = true,
    this.short = false,
  });

  final TargetPlatform platform;
  final bool onMedia;
  final bool scoped;
  final bool short;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _HarnessState extends State<_Harness> with TickerProviderStateMixin {
  late final BarScrollController controller = BarScrollController(vsync: this);

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scaffold = Scaffold(
      extendBody: true,
      body: TopBarHost(
        ground: AppTheme.light().scaffoldBackgroundColor,
        bar: const SizedBox(key: _bar, height: 56, child: Text('top bar')),
        body: ListView.builder(
          key: _list,
          itemCount: widget.short ? 1 : 60,
          itemBuilder: (context, i) =>
              SizedBox(height: 80, child: Text('row $i')),
        ),
      ),
      bottomNavigationBar: AppTabBar(
        active: widget.onMedia ? AppTab.reels : AppTab.home,
        onMedia: widget.onMedia,
        onSelect: (_) {},
      ),
    );
    return MaterialApp(
      theme: AppTheme.light().copyWith(platform: widget.platform),
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: widget.scoped
          ? BarScrollScope(controller: controller, child: scaffold)
          : scaffold,
    );
  }
}

Future<void> _pump(
  WidgetTester tester,
  TargetPlatform platform, {
  bool onMedia = false,
  bool scoped = true,
  bool short = false,
}) async {
  tester.view
    ..physicalSize = _phone
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    _Harness(
      platform: platform,
      onMedia: onMedia,
      scoped: scoped,
      short: short,
    ),
  );
  await tester.pump();
}

double _pillWidth(WidgetTester tester) =>
    tester.getSize(find.byType(FloatingGlass)).width;

double _pillHeight(WidgetTester tester) =>
    tester.getSize(find.byType(FloatingGlass)).height;

double _topBarOpacity(WidgetTester tester) => tester
    .widget<Opacity>(
      find.ancestor(of: find.byKey(_bar), matching: find.byType(Opacity)).first,
    )
    .opacity;

Future<void> _scroll(WidgetTester tester, double dy) =>
    slowDrag(tester, find.byKey(_list), dy);

void main() {
  group('the top bar on a tab screen', () {
    testWidgets('is shown at the top and runs the list under it', (
      tester,
    ) async {
      await _pump(tester, TargetPlatform.android);
      expect(_topBarOpacity(tester), 1);
      final bar = tester.getRect(find.byKey(_bar));
      expect(bar.top, 0);
      // The list's first row starts right under the bar, not beside it.
      expect(tester.getTopLeft(find.text('row 0')).dy, bar.bottom);
      expect(tester.getRect(find.byKey(_list)).top, 0);
    });

    testWidgets('hides on scroll down and floats back on scroll up', (
      tester,
    ) async {
      await _pump(tester, TargetPlatform.android);
      await _scroll(tester, 300);
      await tester.pumpAndSettle();
      expect(_topBarOpacity(tester), 0);
      expect(tester.getRect(find.byKey(_bar)).bottom, lessThanOrEqualTo(0));

      await _scroll(tester, -40);
      await tester.pumpAndSettle();
      expect(_topBarOpacity(tester), 1);
      expect(tester.getRect(find.byKey(_bar)).top, 0);
    });

    testWidgets('is always shown at the top of the list again', (
      tester,
    ) async {
      await _pump(tester, TargetPlatform.android);
      await _scroll(tester, 300);
      await tester.pumpAndSettle();
      expect(_topBarOpacity(tester), 0);
      await tester.fling(find.byKey(_list), const Offset(0, 4000), 4000);
      await tester.pumpAndSettle();
      expect(_topBarOpacity(tester), 1);
    });

    testWidgets('reveals over a shorter distance than it hides', (
      tester,
    ) async {
      await _pump(tester, TargetPlatform.android);
      await _scroll(tester, AppScrollTokens.hideDistance / 2);
      final half = _topBarOpacity(tester);
      expect(half, closeTo(0.5, 0.05));
      await _scroll(tester, -AppScrollTokens.revealDistance / 2);
      expect(_topBarOpacity(tester), closeTo(1, 0.05));
    });

    testWidgets('stays shown with no scope and when the list cannot scroll', (
      tester,
    ) async {
      await _pump(tester, TargetPlatform.android, scoped: false);
      await _scroll(tester, 300);
      await tester.pumpAndSettle();
      expect(find.byType(Opacity), findsNothing);
      expect(tester.getRect(find.byKey(_bar)).top, 0);

      await _pump(tester, TargetPlatform.android, short: true);
      await tester.pumpAndSettle();
      expect(_topBarOpacity(tester), 1);
    });
  });

  for (final platform in <TargetPlatform>[
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    final ios = platform == TargetPlatform.iOS;
    group('the tab bar while scrolling (${platform.name})', () {
      testWidgets(
        ios ? 'tightens on scroll down and returns' : 'never shrinks',
        (tester) async {
          await _pump(tester, platform);
          final fullWidth = _pillWidth(tester);
          final fullHeight = _pillHeight(tester);
          expect(fullHeight, AppLayoutTokens.barHeight);
          await _scroll(tester, 300);
          await tester.pumpAndSettle();
          if (ios) {
            expect(
              _pillWidth(tester),
              closeTo(fullWidth * AppScrollTokens.shrinkWidthScale, 0.01),
            );
            expect(
              _pillHeight(tester),
              closeTo(fullHeight * AppScrollTokens.shrinkHeightScale, 0.01),
            );
            await _scroll(tester, -80);
            await tester.pumpAndSettle();
          } else {
            expect(_pillWidth(tester), fullWidth);
            expect(_pillHeight(tester), fullHeight);
          }
          expect(_pillWidth(tester), fullWidth);
          expect(_pillHeight(tester), fullHeight);
        },
      );
    });
  }

  testWidgets('Reels (onMedia) tightens like every other tab', (tester) async {
    await _pump(tester, TargetPlatform.iOS, onMedia: true);
    final full = _pillWidth(tester);
    await _scroll(tester, 300);
    await tester.pumpAndSettle();
    expect(
      _pillWidth(tester),
      closeTo(full * AppScrollTokens.shrinkWidthScale, 0.01),
    );
    await _scroll(tester, -80);
    await tester.pumpAndSettle();
    expect(_pillWidth(tester), full);
  });

  testWidgets('the bar starts to tighten within a few dp of scroll', (
    tester,
  ) async {
    await _pump(tester, TargetPlatform.iOS);
    final controller = tester
        .state<_HarnessState>(find.byType(_Harness))
        .controller;
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    final full = _pillWidth(tester);
    final gesture = await tester.startGesture(
      tester.getCenter(find.byKey(_list)),
    );
    var now = Duration.zero;
    // A slow finger, 1 dp at a time, until the list has moved 3 dp.
    while (position.pixels < 3) {
      now += const Duration(milliseconds: 16);
      await gesture.moveBy(const Offset(0, -1), timeStamp: now);
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(position.pixels, lessThan(4));
    expect(controller.shrunk, greaterThan(0));
    expect(_pillWidth(tester), lessThan(full));
    // A few more dp: it snaps tight.
    for (var i = 0; i < AppScrollTokens.shrinkTrigger; i++) {
      now += const Duration(milliseconds: 16);
      await gesture.moveBy(const Offset(0, -1), timeStamp: now);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    expect(controller.shrunk, 1);
    // And back within a few dp of scrolling up.
    for (var i = 0; i < AppScrollTokens.shrinkReturn + 1; i++) {
      now += const Duration(milliseconds: 16);
      await gesture.moveBy(const Offset(0, 1), timeStamp: now);
      await tester.pump(const Duration(milliseconds: 16));
    }
    await tester.pumpAndSettle();
    expect(controller.shrunk, 0);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a fast flick tightens the bar too', (tester) async {
    await _pump(tester, TargetPlatform.iOS);
    final full = _pillWidth(tester);
    await tester.fling(find.byKey(_list), const Offset(0, -400), 3000);
    await tester.pumpAndSettle();
    expect(
      _pillWidth(tester),
      closeTo(full * AppScrollTokens.shrinkWidthScale, 0.01),
    );
  });

  testWidgets('reduced motion jumps with no nudge', (tester) async {
    await _pump(tester, TargetPlatform.iOS);
    final controller =
        tester.state<_HarnessState>(find.byType(_Harness)).controller
          ..reduceMotion = true;
    final full = _pillWidth(tester);
    // Under the trigger: no nudge at all.
    controller.handle(
      ScrollUpdateNotification(
        metrics: tester
            .state<ScrollableState>(find.byType(Scrollable))
            .position
            .copyWith(pixels: 2),
        context: tester.element(find.byKey(_list)),
        scrollDelta: 2,
      ),
    );
    await tester.pump();
    expect(controller.shrunk, 0);
    expect(_pillWidth(tester), full);
    await _scroll(tester, 300);
    expect(controller.shrunk, 1);
    await tester.pump();
    expect(
      _pillWidth(tester),
      closeTo(full * AppScrollTokens.shrinkWidthScale, 0.01),
    );
  });

  testWidgets('a tightened tab keeps a 48 touch target', (tester) async {
    await _pump(tester, TargetPlatform.iOS);
    await _scroll(tester, 300);
    await tester.pumpAndSettle();
    final size = tester.getSize(find.bySemanticsLabel('Measure'));
    expect(size.width, greaterThanOrEqualTo(48));
    expect(size.height, greaterThanOrEqualTo(48));
  });

  testWidgets('reset shows both bars at once', (tester) async {
    await _pump(tester, TargetPlatform.iOS);
    await _scroll(tester, 300);
    await tester.pumpAndSettle();
    final controller = tester
        .state<_HarnessState>(find.byType(_Harness))
        .controller;
    expect(controller.hidden, 1);
    expect(controller.shrunk, 1);
    controller.reset();
    await tester.pump();
    expect(controller.hidden, 0);
    expect(controller.shrunk, 0);
  });

  testWidgets('a Reels page swipe tightens, and swiping back returns', (
    tester,
  ) async {
    const reels = Key('reels');
    late BarScrollController controller;
    await tester.pumpWidget(
      MaterialApp(
        home: _Owner(
          onController: (c) => controller = c,
          child: BarScrollListener(
            child: PageView.builder(
              key: reels,
              scrollDirection: Axis.vertical,
              itemCount: 4,
              itemBuilder: (context, i) => Text('reel $i'),
            ),
          ),
        ),
      ),
    );
    // A quick swipe: the finger covers less than the trigger and the
    // page's own speed does the rest.
    await tester.fling(find.byKey(reels), const Offset(0, -200), 2500);
    await tester.pumpAndSettle();
    expect(controller.shrunk, 1);
    await tester.fling(find.byKey(reels), const Offset(0, 200), 2500);
    await tester.pumpAndSettle();
    expect(controller.shrunk, 0);
  });
}

/// Owns a controller and puts it in scope for [child].
class _Owner extends StatefulWidget {
  const _Owner({required this.child, required this.onController});

  final Widget child;
  final ValueChanged<BarScrollController> onController;

  @override
  State<_Owner> createState() => _OwnerState();
}

class _OwnerState extends State<_Owner> with TickerProviderStateMixin {
  late final BarScrollController controller = BarScrollController(vsync: this);

  @override
  void initState() {
    super.initState();
    widget.onController(controller);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      BarScrollScope(controller: controller, child: widget.child);
}
