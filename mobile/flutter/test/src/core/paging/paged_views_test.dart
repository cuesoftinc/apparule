import 'dart:async';

import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/paging/paged_views.dart';
import 'package:apparule/src/core/paging/tick_spinner.dart';
import 'package:flutter/cupertino.dart' show CupertinoSliverRefreshControl;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  Widget list(
    PagedState<int> state, {
    required VoidCallback onLoadMore,
    VoidCallback? onRetry,
    Future<void> Function()? onRefresh,
  }) => PagedListView<int>(
    state: state,
    skeleton: const SizedBox(key: Key('foot-skeleton'), height: 100),
    screenInsets: false,
    itemBuilder: (context, item, index) =>
        SizedBox(height: 100, child: Text('row $item')),
    onLoadMore: onLoadMore,
    onRetry: onRetry ?? () {},
    onRefresh: onRefresh,
  );

  PagedState<int> ids(
    int n, {
    String? next,
    bool loading = false,
    Object? error,
  }) => PagedState<int>(
    items: List<int>.generate(n, (i) => i),
    nextCursor: next,
    loadingMore: loading,
    loadMoreError: error,
  );

  testWidgets('asks for the next page one screen before the end, not before', (
    tester,
  ) async {
    var asked = 0;
    await pumpComponent(
      tester,
      list(ids(40, next: '40'), onLoadMore: () => asked++),
    );
    expect(
      asked,
      0,
      reason: '4000 px of rows, 800 px screen: far from the end',
    );

    await tester.drag(find.byType(Scrollable), const Offset(0, -2000));
    await tester.pump();
    expect(asked, 0, reason: '1200 px left is more than a screen');

    await tester.drag(find.byType(Scrollable), const Offset(0, -600));
    await tester.pump();
    expect(asked, greaterThan(0));
  });

  testWidgets('a short first page that does not fill the screen asks at once', (
    tester,
  ) async {
    var asked = 0;
    await pumpComponent(
      tester,
      list(ids(3, next: '3'), onLoadMore: () => asked++),
    );
    await tester.pump();
    expect(asked, greaterThan(0));
  });

  testWidgets('the last page asks for nothing and shows no end line', (
    tester,
  ) async {
    var asked = 0;
    await pumpComponent(tester, list(ids(3), onLoadMore: () => asked++));
    await tester.drag(find.byType(Scrollable), const Offset(0, -300));
    await tester.pump();
    expect(asked, 0);
    expect(find.byKey(const Key('foot-skeleton')), findsNothing);
    expect(find.textContaining('end'), findsNothing);
  });

  testWidgets('shows its skeleton at the foot while the next page loads', (
    tester,
  ) async {
    await pumpComponent(
      tester,
      list(ids(3, next: '3', loading: true), onLoadMore: () {}),
    );
    expect(find.byKey(const Key('foot-skeleton')), findsOneWidget);
  });

  testWidgets('a failed page shows Try Again, stops asking and retries', (
    tester,
  ) async {
    var asked = 0;
    var retried = 0;
    await pumpComponent(
      tester,
      list(
        ids(3, next: '3', error: StateError('x')),
        onLoadMore: () => asked++,
        onRetry: () => retried++,
      ),
    );
    await tester.pump();
    expect(asked, 0);
    await tester.tap(find.text('Try Again'));
    expect(retried, 1);
  });

  for (final platform in <TargetPlatform>[
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    testWidgets("${platform.name}: the pull is Instagram's, one control, and "
        'refreshes only past the mark', (tester) async {
      final done = Completer<void>();
      var refreshed = 0;
      await pumpComponent(
        tester,
        list(
          ids(10),
          onLoadMore: () {},
          onRefresh: () {
            refreshed++;
            return done.future;
          },
        ),
        platform: platform,
      );
      expect(
        find.byType(CupertinoSliverRefreshControl, skipOffstage: false),
        findsOneWidget,
      );
      expect(find.byType(RefreshIndicator), findsNothing);

      // Short of the mark: it lets go without refreshing. A finger drag
      // moves the list by about half of what it travels past the edge.
      await tester.drag(find.byType(Scrollable), const Offset(0, 40));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(refreshed, 0);

      await tester.drag(find.byType(Scrollable), const Offset(0, 600));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(refreshed, 1);
      done.complete();
      await tester.pump(const Duration(seconds: 2));
      expect(tester.takeException(), isNull);
    });
  }

  test('the ticks fill one by one and arm at six of eight', () {
    expect(ticksFor(0), 0);
    expect(ticksFor(fullPull / tickCount), 1);
    expect(ticksFor(triggerPull), 6);
    expect(ticksFor(fullPull), tickCount);
    expect(ticksFor(fullPull * 3), tickCount);
    expect(triggerPull / fullPull * tickCount, 6);
  });

  testWidgets('a thread (reverse) asks for older rows when scrolled up', (
    tester,
  ) async {
    var asked = 0;
    await pumpComponent(
      tester,
      PagedListView<int>(
        state: ids(40, next: 'older'),
        skeleton: const SizedBox(height: 100),
        reverse: true,
        screenInsets: false,
        itemBuilder: (context, item, index) =>
            SizedBox(height: 100, child: Text('msg $item')),
        onLoadMore: () => asked++,
        onRetry: () {},
      ),
    );
    expect(asked, 0);
    expect(find.text('msg 0'), findsOneWidget, reason: 'newest at the bottom');
    await tester.drag(find.byType(Scrollable), const Offset(0, 3300));
    await tester.pump();
    expect(asked, greaterThan(0));
  });

  testWidgets(
    'the scroll position survives the list going from asking to not',
    (tester) async {
      await pumpComponent(
        tester,
        list(ids(40, next: '40'), onLoadMore: () {}),
      );
      await tester.drag(find.byType(Scrollable), const Offset(0, -1500));
      await tester.pump();
      final before = tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position
          .pixels;
      await pumpComponent(
        tester,
        list(ids(40, next: '40', loading: true), onLoadMore: () {}),
      );
      expect(
        tester.state<ScrollableState>(find.byType(Scrollable)).position.pixels,
        before,
      );
    },
  );
}
