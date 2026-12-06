import 'dart:convert';

import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/caught_up_divider.dart';
import 'package:apparule/src/core/ui/double_tap_like.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/feed_tabs.dart';
import 'package:apparule/src/core/ui/fit_readout.dart';
import 'package:apparule/src/core/ui/story_rail_item.dart';
import 'package:apparule/src/core/ui/video_plate.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/report_reason.dart';
import 'package:apparule/src/features/feed/presentation/curated_feed_view_model.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_screen.dart';
import 'package:apparule/src/features/feed/presentation/post_detail_screen.dart';
import 'package:apparule/src/features/messaging/presentation/messages_screen.dart';
import 'package:apparule/src/features/profile/presentation/notifications_screen.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_screen.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/notched.dart';
import '../../../../helpers/pump_app.dart';

/// C2 over the seeded fake in the Figma `Feed` frame: the tabs over full-bleed
/// look plates. Runs at the 393px frame width: any overflow fails the test.
void main() {
  const frame = Size(393, 852);

  Future<void> bootToFeed(
    WidgetTester tester, {
    PostRepositoryFake? postRepository,
    Size size = frame,
    bool following = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      postRepository: postRepository,
    );
    // No tab shows the full-bleed feed now; open it over the app.
    await openFullBleedFeed(tester);
    if (following) {
      await tester.tap(find.bySemanticsLabel('Following').first);
      await tester.pumpAndSettle();
    }
  }

  Future<void> pumpBootedAppHelper(
    WidgetTester tester,
    SafetyRepositoryFake safety,
  ) async {
    tester.view.physicalSize = frame;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      safetyRepository: safety,
    );
    await openFullBleedFeed(tester);
    await tester.tap(find.bySemanticsLabel('Following').first);
    await tester.pumpAndSettle();
  }

  AppVideoPlate firstPlate(WidgetTester tester) =>
      tester.widget<AppVideoPlate>(find.byType(AppVideoPlate).first);

  testWidgets('opens on For You with the Figma tabs and a look plate', (
    tester,
  ) async {
    await bootToFeed(tester, following: false);

    final tabs = tester.widget<AppFeedTabs<FeedTab>>(
      find.byType(AppFeedTabs<FeedTab>),
    );
    expect(tabs.selected, FeedTab.forYou);
    expect(tabs.tabs.map((tab) => tab.$2), <String>[
      'Following',
      'For You',
      'Runways',
    ]);
    expect(find.byType(AppVideoPlate), findsOneWidget);
    expect(find.text('Made to Measure'), findsOneWidget);
    expect(find.text('Fits You'), findsOneWidget);
  });

  testWidgets('Following shows the story rail and the newest followed look', (
    tester,
  ) async {
    await bootToFeed(tester);

    expect(find.byType(StoryRailItem), findsNWidgets(2));
    final plate = firstPlate(tester);
    expect(plate.designer, 'Maison Adaora');
    expect(plate.city, 'Lagos');
    expect(plate.price, '₦420,000');
    expect(plate.madeLabel, 'Made to Measure');
    expect(find.text('18'), findsOneWidget);
  });

  testWidgets('the fit badge reads the viewer vault', (tester) async {
    await bootToFeed(tester);

    final fit = tester.widget<AppFitReadout>(find.byType(AppFitReadout));
    expect(fit.title, 'Fits You');
    expect(fit.detail, matches(RegExp(r'^(Bust|Chest) \d+\.\d in · Shoulder')));
  });

  testWidgets('Runways narrows to the runway looks', (tester) async {
    await bootToFeed(
      tester,
      postRepository: PostRepositoryFake(bundle: _RunwayAssetBundle()),
      following: false,
    );

    await tester.tap(find.bySemanticsLabel('Runways').first);
    await tester.pumpAndSettle();

    expect(firstPlate(tester).designer, 'Yaba Thread Club');
    expect(find.text('On request'), findsOneWidget);
  });

  testWidgets('the like toggle is a real fake-state mutation', (tester) async {
    final repository = PostRepositoryFake();
    await bootToFeed(tester, postRepository: repository);

    expect(find.text('18'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Like').first);
    await tester.pumpAndSettle();
    expect(find.text('19'), findsOneWidget);

    // The repository — not widget state — carries the change.
    final post = await repository.post('post-adaora-lace-aso-ebi');
    expect(post.liked, isTrue);
    expect(post.likeCount, 19);
  });

  testWidgets('a double tap on the plate likes with the heart burst', (
    tester,
  ) async {
    final repository = PostRepositoryFake();
    await bootToFeed(tester, postRepository: repository);

    // The boot ran reduced motion so the picture sweeps settled; the burst
    // is drawn only with motion on.
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await tester.pump();

    const zone = Offset(100, 300);
    await tester.tapAt(zone);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(zone);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(HeartBurst), findsOneWidget);
    await tester.pump(HeartBurst.duration + const Duration(milliseconds: 1));
    await tester.pump();
    expect(find.byType(HeartBurst), findsNothing);

    final post = await repository.post('post-adaora-lace-aso-ebi');
    expect(post.liked, isTrue);
  });

  testWidgets('a double tap under Reduce Motion likes with no burst', (
    tester,
  ) async {
    final repository = PostRepositoryFake();
    await bootToFeed(tester, postRepository: repository);

    const zone = Offset(100, 300);
    await tester.tapAt(zone);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(zone);
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(HeartBurst), findsNothing);

    final post = await repository.post('post-adaora-lace-aso-ebi');
    expect(post.liked, isTrue);
  });

  testWidgets('the save toggle mutates fake state and shows the MI-3 '
      'first-save toast exactly once per install', (tester) async {
    final repository = PostRepositoryFake();
    await bootToFeed(tester, postRepository: repository);

    await tester.tap(find.bySemanticsLabel('Save').first);
    await tester.pumpAndSettle();

    final post = await repository.post('post-adaora-lace-aso-ebi');
    expect(post.saved, isTrue);
    expect(find.text('Saved to your looks'), findsOneWidget);

    // Dismiss the snack (with semantics enabled — always, in tests —
    // action-bearing snacks persist for accessible navigation), then
    // unsave and save again: no re-toast (persisted install-level gate;
    // un-save itself never toasts).
    await tester.drag(find.text('Saved to your looks'), const Offset(0, 80));
    await tester.pumpAndSettle();
    expect(find.text('Saved to your looks'), findsNothing);
    await tester.tap(find.bySemanticsLabel('Remove from saved').first);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Save').first);
    await tester.pumpAndSettle();
    expect(find.text('Saved to your looks'), findsNothing);
  });

  testWidgets('a C2 save reads back on the You tab Looks grid', (tester) async {
    await bootToFeed(tester);

    await tester.tap(find.bySemanticsLabel('Save').first);
    await tester.pumpAndSettle();

    // The full-bleed feed is pushed over the app: close it, then open C9.
    Navigator.of(
      tester.element(find.byType(HomeFeedScreen)),
      rootNavigator: true,
    ).pop();
    await tester.pumpAndSettle();
    routerOf(tester).go(const ProfileRoute().location);
    await tester.pumpAndSettle();

    expect(
      find.bySemanticsLabel(
        'Matching champagne lace bridesmaid gowns in four different cuts, '
        'one-shoulder, sweetheart, high neck and off-the-shoulder, a hotel '
        'suite with morning light on a white bed, getting-ready atmosphere',
      ),
      findsOneWidget,
    );
  });

  testWidgets('swiping up lands on the MI-6 caught-up page', (tester) async {
    await bootToFeed(tester);

    for (
      var i = 0;
      i < 6 && find.byType(CaughtUpDivider).evaluate().isEmpty;
      i++
    ) {
      await tester.fling(
        find.byType(AppVideoPlate).first,
        const Offset(0, -500),
        2000,
      );
      await tester.pumpAndSettle();
    }
    expect(find.text('You’re all caught up'), findsOneWidget);
  });

  testWidgets('a long press opens the post options sheet, and Submit Report '
      'arms only after a reason', (tester) async {
    final safety = SafetyRepositoryFake();
    await pumpBootedAppHelper(tester, safety);
    await tester.longPressAt(const Offset(100, 300));
    await tester.pumpAndSettle();
    expect(find.text('Post Options'), findsOneWidget);
    expect(find.text('Copy Link'), findsOneWidget);

    await tester.tap(find.text('Report Post'));
    await tester.pumpAndSettle();

    final submit = find.widgetWithText(Button, 'Submit Report');
    expect(tester.widget<Button>(submit).onPressed, isNull);

    await tester.tap(find.text('Spam or scam'));
    await tester.pumpAndSettle();
    expect(tester.widget<Button>(submit).onPressed, isNotNull);

    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Report sent'), findsOneWidget);
    expect(safety.filedReports, hasLength(1));
    expect(safety.filedReports.single.reason, ReportReason.spam);
  });

  testWidgets('MI-5 refresh keeps the rendered look — no skeleton '
      'mid-gesture (D28)', (tester) async {
    await bootToFeed(tester);
    expect(find.byType(AppVideoPlate), findsOneWidget);

    // Pull past the 72px threshold and release.
    await tester.drag(find.byType(AppVideoPlate).first, const Offset(0, 160));
    await tester.pump();

    expect(find.byType(AppVideoPlate), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(AppVideoPlate), findsOneWidget);
  });

  testWidgets('a failed like toasts and leaves the plate at the old truth '
      '(MI-18/CLASS 4)', (tester) async {
    final repository = PostRepositoryFake()..failNext = Exception('500');
    await bootToFeed(tester, postRepository: repository);

    expect(find.text('18'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Like').first);
    await tester.pumpAndSettle();

    expect(find.text('Something went wrong — try again.'), findsOneWidget);
    expect(find.text('18'), findsOneWidget);
    expect(find.text('19'), findsNothing);
  });

  testWidgets('the designer name opens the designer C9 profile', (
    tester,
  ) async {
    await bootToFeed(tester);

    await tester.tap(find.bySemanticsLabel('View maisonadaora profile').first);
    await tester.pumpAndSettle();

    final profile = tester.widget<PublicProfileScreen>(
      find.byType(PublicProfileScreen),
    );
    expect(profile.username, 'maisonadaora');
  });

  testWidgets('the caption opens the post detail', (tester) async {
    await bootToFeed(tester);

    await tester.tap(find.bySemanticsLabel('Open post').first);
    await tester.pumpAndSettle();

    expect(find.byType(PostDetailScreen), findsOneWidget);
  });

  testWidgets('the comments button opens the comments sheet', (tester) async {
    await bootToFeed(tester);

    await tester.tap(find.bySemanticsLabel('Comments').first);
    await tester.pumpAndSettle();

    expect(find.text('Comments'), findsOneWidget);
  });

  testWidgets('a story ring opens the designer C9 profile and consumes '
      'the ring', (tester) async {
    final repository = PostRepositoryFake();
    await bootToFeed(tester, postRepository: repository);

    final firstStory = tester.widget<StoryRailItem>(
      find.byType(StoryRailItem).first,
    );
    expect(firstStory.state, StoryRailItemState.unseen);

    await tester.tap(find.byType(StoryRailItem).first);
    await tester.pumpAndSettle();

    final profile = tester.widget<PublicProfileScreen>(
      find.byType(PublicProfileScreen),
    );
    expect(profile.username, firstStory.username);

    final stories = await repository.storyRail();
    expect(
      stories
          .firstWhere((entry) => entry.username == firstStory.username)
          .unseen,
      isFalse,
    );
  });

  testWidgets('the bell opens C10', (tester) async {
    await bootToFeed(tester, following: false);

    await tester.tap(find.bySemanticsLabel('Notifications'));
    await tester.pumpAndSettle();

    // The full-bleed feed is pushed over the app, so C10 sits beneath it.
    expect(
      routerOf(tester).routerDelegate.currentConfiguration.uri.path,
      const NotificationsRoute().location,
    );
    expect(
      find.byType(NotificationsScreen, skipOffstage: false),
      findsOneWidget,
    );
  });

  testWidgets('the send icon lands on the Messages tab', (tester) async {
    await bootToFeed(tester, following: false);

    await tester.tap(find.bySemanticsLabel('Messages').first);
    await tester.pumpAndSettle();

    // The full-bleed feed is pushed over the app, so Messages sits beneath it.
    expect(
      routerOf(tester).routerDelegate.currentConfiguration.uri.path,
      const MessagesRoute().location,
    );
    expect(find.byType(MessagesScreen, skipOffstage: false), findsOneWidget);
  });

  testWidgets('an empty follow graph renders the feed empty state', (
    tester,
  ) async {
    await bootToFeed(
      tester,
      postRepository: PostRepositoryFake(bundle: _EmptyAssetBundle()),
    );

    expect(find.byType(EmptyState), findsOneWidget);
    expect(find.text('Follow designers to fill your feed'), findsOneWidget);
  });

  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await bootToFeed(tester, following: false);
    await expectContentClearOfTopInsets(tester);
  });

  for (final brightness in <ThemeMode>[ThemeMode.light, ThemeMode.dark]) {
    for (final platform in <TargetPlatform>[
      TargetPlatform.iOS,
      TargetPlatform.android,
    ]) {
      testWidgets('draws the plate in ${brightness.name} on ${platform.name} '
          'without overflow', (tester) async {
        tester.view
          ..physicalSize = frame
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpApp(
          reducedMotion: true,
          Builder(
            builder: (context) => Theme(
              data: Theme.of(context).copyWith(platform: platform),
              child: const HomeFeedScreen(),
            ),
          ),
          themeMode: brightness,
        );
        await tester.pumpAndSettle();

        expect(find.byType(AppVideoPlate), findsOneWidget);
        expect(find.text('For You'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }
}

/// Simulates a prod bundle: every seed lookup is a missing asset.
/// The seed with one look tagged `runway`, so the Runways tab has one to
/// narrow to (the C47 seed carries no runway-tagged look).
class _RunwayAssetBundle extends PlatformAssetBundle {
  static const String _postsAsset = 'assets/seed/dev/posts.json';

  @override
  Future<String> loadString(String key, {bool cache = true}) async {
    final raw = await super.loadString(key, cache: cache);
    if (key != _postsAsset) {
      return raw;
    }
    final seed = jsonDecode(raw) as Map<String, dynamic>;
    for (final post in seed['posts'] as List<dynamic>) {
      final map = post as Map<String, dynamic>;
      if (map['id'] == 'post-ytc-night-set') {
        map['style_tags'] = <Object?>[
          ...map['style_tags'] as List<dynamic>,
          'runway',
        ];
      }
    }
    return jsonEncode(seed);
  }
}

class _EmptyAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    throw FlutterError('Unable to load asset: $key');
  }
}
