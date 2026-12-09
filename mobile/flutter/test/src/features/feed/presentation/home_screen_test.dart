import 'package:apparule/src/core/ui/feed_post.dart';
import 'package:apparule/src/core/ui/feed_tabs.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/story_tray.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/data/feed_repository.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/feed/presentation/curated_feed_view_model.dart';
import 'package:apparule/src/features/stories/data/story_repository_fake.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:apparule/src/features/stories/presentation/story_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';

class _Feed implements FeedRepository {
  _Feed({this.fail = false});

  final bool fail;

  @override
  Future<List<FeedItem>> following({int page = 0}) async {
    if (fail) throw StateError('offline');
    return const <FeedItem>[];
  }

  @override
  Future<List<FeedItem>> forYou({int page = 0}) => following(page: page);
}

/// Home in the Figma `Feed` frames: header, tabs, story tray and the list.
/// A tray that carries one sponsored group, as the engine serves it.
class _TrayWithAd extends StoryRepositoryFake {
  @override
  Future<List<StoryTrayEntry>> tray() async => <StoryTrayEntry>[
    StoryTrayEntry(
      username: StoryTrayEntry.adKey('serve-1'),
      displayName: 'Kola Studio',
      avatarAsset: '',
      kind: StoryTrayKind.unseen,
      ad: const ServedAd(
        serveId: 'serve-1',
        advertiser: 'Kola Studio',
        advertiserUsername: 'kola.studio',
        kind: 'story_ad',
        mediaUrl: '/demo/body-render-front.jpg',
      ),
    ),
    ...await super.tray(),
  ];
}

void main() {
  const frame = Size(393, 852);

  Future<void> boot(WidgetTester tester, {FeedRepository? feed}) async {
    tester.view.physicalSize = frame;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      feedRepository: feed,
    );
  }

  testWidgets('draws the header, the tabs, the story tray and the first card', (
    tester,
  ) async {
    await boot(tester);
    expect(find.bySemanticsLabel('Create'), findsOneWidget);
    expect(find.bySemanticsLabel('Notifications'), findsOneWidget);
    final tabs = tester.widget<AppFeedTabs<FeedTab>>(
      find.byType(AppFeedTabs<FeedTab>),
    );
    expect(tabs.selected, FeedTab.following);
    expect(tabs.tabs.map((t) => t.$2), <String>['Following', 'For You']);
    expect(find.byType(StoryTray), findsOneWidget);
    expect(find.byType(FeedPost), findsWidgets);
  });

  testWidgets('a sponsored story group is captioned Sponsored and a hidden one '
      'leaves the tray', (tester) async {
    tester.view.physicalSize = frame;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      storyRepository: _TrayWithAd(),
    );
    expect(
      find.descendant(
        of: find.byType(StoryTray),
        matching: find.text('Sponsored'),
      ),
      findsOneWidget,
    );
    ProviderScope.containerOf(
      tester.element(find.byType(StoryTray)),
    ).read(hiddenStoryAdsProvider.notifier).hide('serve-1');
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byType(StoryTray),
        matching: find.text('Sponsored'),
      ),
      findsNothing,
    );
  });

  testWidgets('For You swaps the list', (tester) async {
    await boot(tester);
    await tester.tap(find.text('For You'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<AppFeedTabs<FeedTab>>(find.byType(AppFeedTabs<FeedTab>))
          .selected,
      FeedTab.forYou,
    );
    expect(find.byType(FeedPost), findsWidgets);
  });

  testWidgets('an empty feed shows the Empty State and Find Designers', (
    tester,
  ) async {
    await boot(tester, feed: _Feed());
    expect(find.text('Follow designers to fill your feed'), findsOneWidget);
    expect(
      find.text('Follow designers to see their stories here'),
      findsOneWidget,
    );
    expect(find.text('Find Designers'), findsOneWidget);
    expect(find.byType(FeedPost), findsNothing);
  });

  for (final tab in <(String, String, String, String)>[
    (
      'Following',
      'Follow designers to fill your feed',
      'Posts, Reels and looks from designers you follow show up here.',
      'Find Designers',
    ),
    (
      'For You',
      'Your feed is warming up',
      'Explore looks and follow designers to shape what you see.',
      'Explore Looks',
    ),
  ]) {
    testWidgets('the ${tab.$1} empty state reads as drawn, 76 below the tray', (
      tester,
    ) async {
      await boot(tester, feed: _Feed());
      await tester.tap(find.text(tab.$1).first);
      await tester.pumpAndSettle();

      expect(find.text(tab.$2), findsOneWidget);
      expect(find.text(tab.$3), findsOneWidget);
      expect(find.text(tab.$4), findsOneWidget);
      final tray = tester.getRect(find.byType(StoryTray));
      final state = tester.getRect(find.byType(StateMessage));
      expect(state.top - tray.bottom, 76);
      expect(state.center.dx, closeTo(393 / 2, 0.5));
    });
  }

  testWidgets('a failed load shows the Error State and Try Again', (
    tester,
  ) async {
    await boot(tester, feed: _Feed(fail: true));
    expect(find.text('Couldn’t load your feed'), findsOneWidget);
    expect(find.text('Check your connection and try again.'), findsOneWidget);
    expect(find.byType(StateMessage), findsOneWidget);
    expect(find.text('Try Again'), findsOneWidget);
  });
}
