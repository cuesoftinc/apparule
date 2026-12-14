import 'package:apparule/src/core/ui/feed_post.dart';
import 'package:apparule/src/core/ui/feed_tabs.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/story_tray.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/data/feed_repository.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/feed/presentation/curated_feed_view_model.dart';
import 'package:apparule/src/features/profile/presentation/notifications_view_model.dart'
    show viewerFollowingSetProvider;
import 'package:apparule/src/features/stories/data/story_repository_fake.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:apparule/src/features/stories/presentation/story_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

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

  Future<void> boot(
    WidgetTester tester, {
    FeedRepository? feed,
    Set<String>? following,
  }) async {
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
      overrides: <Override>[
        if (following != null)
          viewerFollowingSetProvider.overrideWith((ref) async => following),
      ],
    );
  }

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

  testWidgets('the stories row is fully visible at rest, under the top bar', (
    tester,
  ) async {
    await boot(tester);
    final list = tester.state<ScrollableState>(
      find
          .ancestor(
            of: find.byType(StoryTray),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    final tray = tester.getRect(find.byType(StoryTray));
    final viewport = tester.getRect(find.byWidget(list.widget).first);
    final bar = tester.getRect(find.text('Following'));
    expect(list.position.pixels, 0);
    expect(tray.top, greaterThanOrEqualTo(bar.bottom));
    expect(tray.bottom, lessThanOrEqualTo(viewport.bottom));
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
    await boot(tester, feed: _Feed(), following: const <String>{});
    expect(find.text('Follow designers to fill your feed'), findsOneWidget);
    expect(
      find.text('Follow designers to see their stories here'),
      findsOneWidget,
    );
    expect(find.text('Find Designers'), findsOneWidget);
    expect(find.byType(FeedPost), findsNothing);
  });

  testWidgets('a failed load shows the Error State and Try Again', (
    tester,
  ) async {
    await boot(tester, feed: _Feed(fail: true));
    expect(find.text('Couldn’t load your feed'), findsOneWidget);
    expect(find.text('Check your connection and try again.'), findsOneWidget);
    expect(find.byType(StateMessage), findsOneWidget);
    expect(find.text('Try Again'), findsOneWidget);
  });

  testWidgets('an empty Following feed of someone who follows people says '
      'they have not posted (N224)', (tester) async {
    await boot(tester, feed: _Feed(), following: const <String>{'kemi.asoebi'});
    expect(find.text('People you follow haven’t posted yet'), findsOneWidget);
    expect(
      find.text('No new stories from people you follow'),
      findsOneWidget,
    );
    expect(find.text('Follow designers to fill your feed'), findsNothing);
  });
}
