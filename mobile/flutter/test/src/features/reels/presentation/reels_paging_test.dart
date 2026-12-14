import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';
import 'package:apparule/src/features/reels/presentation/reels_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/paged_fakes.dart';
import '../../../../helpers/pump_app.dart';

Future<void> _pump(WidgetTester tester, PagedReels reels) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(const ReelsScreen(), reelRepository: reels);
  // The track repeats, so never settle.
  await tester.pump(const Duration(milliseconds: 400));
}

/// Swipes [pages] Reels up, one at a time.
Future<void> _swipe(WidgetTester tester, int pages) async {
  for (var i = 0; i < pages; i++) {
    await tester.drag(find.byType(PageView), const Offset(0, -852));
    await tester.pump(const Duration(milliseconds: 600));
  }
}

PagedState<Reel> _state(WidgetTester tester, ReelsTab tab) =>
    ProviderScope.containerOf(
      tester.element(find.byType(ReelsScreen)),
    ).read(reelsListProvider(tab)).requireValue;

void main() {
  testWidgets('the pager opens on a first page and reads the next one within '
      'three Reels of the end, without a repeat', (tester) async {
    final reels = PagedReels();
    await _pump(tester, reels);
    expect(reels.forYou.asked, <String?>[null]);
    expect(_state(tester, ReelsTab.reels).items, hasLength(20));

    await _swipe(tester, 16);
    expect(reels.forYou.asked, <String?>[null], reason: 'four from the end');

    await _swipe(tester, 1);
    expect(reels.forYou.asked, <String?>[null, '20']);

    await _swipe(tester, 20);
    expect(reels.forYou.asked, <String?>[null, '20', '40']);
    final state = _state(tester, ReelsTab.reels);
    expect(state.items, hasLength(45));
    expect(state.items.map((r) => r.id).toSet(), hasLength(45));
    expect(state.hasMore, isFalse);
  });

  testWidgets('a failed next page keeps the Reels, shows Try Again at the '
      'last one and the retry reads it', (tester) async {
    final reels = PagedReels();
    reels.forYou.failOnce = '20';
    await _pump(tester, reels);

    await _swipe(tester, 17);
    expect(_state(tester, ReelsTab.reels).loadMoreError, isNotNull);
    expect(_state(tester, ReelsTab.reels).items, hasLength(20));
    expect(find.text('Try Again'), findsNothing, reason: 'not at the end yet');

    await _swipe(tester, 2);
    expect(find.text('Try Again'), findsOneWidget);

    await tester.tap(find.text('Try Again'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(reels.forYou.asked, <String?>[null, '20', '20']);
    expect(_state(tester, ReelsTab.reels).items, hasLength(40));
    expect(find.text('Try Again'), findsNothing);
  });

  testWidgets('Following pages on its own', (tester) async {
    final reels = PagedReels();
    await _pump(tester, reels);

    await tester.tap(find.text('Following').first);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 400));
    expect(reels.following.asked, <String?>[null]);

    await _swipe(tester, 17);
    expect(reels.following.asked, <String?>[null, '20']);
    expect(_state(tester, ReelsTab.following).items, hasLength(40));
  });
}
