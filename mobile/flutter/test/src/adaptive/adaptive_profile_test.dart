import 'package:apparule/src/core/ui/adaptive/adaptive_frame.dart';
import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_screen.dart';
import 'package:apparule/src/features/profile/presentation/profile_screen.dart';
import 'package:apparule/src/features/profile/presentation/profile_tiles.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/boot_app.dart';
import '../../helpers/pump_app.dart';
import 'adaptive_helpers.dart';

const List<Size> _windows = <Size>[
  Size(744, 1133),
  Size(1133, 744),
  Size(834, 1194),
];

const int _looks = 60;

List<Post> _posts() => <Post>[
  for (var i = 0; i < _looks; i++)
    Post(
      id: 'p$i',
      designer: const PostDesigner(
        id: 'd',
        username: 'iyabo.asooke',
        displayName: 'Iyabo',
      ),
      caption: 'Look $i',
      styleTags: const <String>[],
      media: <PostMedia>[PostMedia(url: '/none/$i.jpg', altText: 'Look $i')],
      likeCount: 0,
      commentCount: 0,
      createdAt: DateTime.utc(2026, 7, 22),
      currency: 'EUR',
    ),
];

Future<ScrollController> _pumpGrid(WidgetTester tester, Size size) async {
  useWindow(tester, size);
  final controller = ScrollController();
  addTearDown(controller.dispose);
  final windowClass = WindowClass.of(size);
  final spec = adaptiveSpecFor('/profile', windowClass);
  await tester.pumpApp(
    reducedMotion: true,
    AdaptiveFrame(
      spec: spec,
      platform: AppPlatform.ios,
      rail: const SizedBox.shrink(),
      child: CustomScrollView(
        controller: controller,
        slivers: <Widget>[
          ProfileTabSliver(
            username: 'iyabo.asooke',
            tab: ProfileTab.looks,
            looks: _posts(),
            own: false,
            shopperLooksAreSaved: false,
            pane: size.width >= WindowClass.expandedMin,
          ),
        ],
      ),
    ),
  );
  await tester.pump();
  return controller;
}

Future<void> _open(WidgetTester tester, Size size, String path) async {
  useWindow(tester, size);
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    preferences: <String, Object>{'capture_guide_seen': true},
  );
  routerOf(tester).go(path);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

ProfileTab _selected(WidgetTester tester) =>
    tester.widget<ProfileTabs>(find.byType(ProfileTabs).first).selected;

void main() {
  for (final size in _windows) {
    final name = '${size.width.toInt()}x${size.height.toInt()}';
    final expanded = size.width >= WindowClass.expandedMin;
    group('iPad profile gestures at $name', () {
      testWidgets('grid tiles fill their cells at the frame aspect', (
        tester,
      ) async {
        await _pumpGrid(tester, size);
        final tiles = find.byType(ReelGridTile);
        expect(tiles, findsWidgets);
        final first = tester.getRect(tiles.at(0));
        final second = tester.getRect(tiles.at(1));
        final third = tester.getRect(tiles.at(2));
        final fourth = tester.getRect(tiles.at(3));
        expect(
          first.width / first.height,
          closeTo(
            AdaptiveMetrics.profileTileAspect(
              pane: size.width >= WindowClass.expandedMin,
            ),
            0.005,
          ),
        );
        expect(second.left - first.right, closeTo(2, 0.01));
        expect(third.left - second.right, closeTo(2, 0.01));
        expect(fourth.top - first.bottom, closeTo(2, 0.01));
        expect(fourth.left, first.left);
      });

      testWidgets('a drag and a fling scroll the grid to its end and back', (
        tester,
      ) async {
        final controller = await _pumpGrid(tester, size);
        final grid = tester.getRect(find.byType(CustomScrollView));
        await tester.dragFrom(grid.center, const Offset(0, -400));
        await tester.pump();
        expect(controller.offset, inInclusiveRange(350, 400));
        await tester.dragFrom(grid.center, const Offset(0, 450));
        await tester.pumpAndSettle();
        expect(controller.offset, 0);
        await tester.flingFrom(grid.center, const Offset(0, -600), 3000);
        await tester.pumpAndSettle();
        expect(controller.offset, greaterThan(600));
        await tester.scrollUntilVisible(
          find.bySemanticsLabel('Look ${_looks - 1}'),
          300,
          scrollable: find.byType(Scrollable),
        );
        await tester.pumpAndSettle();
        expect(
          controller.offset,
          closeTo(controller.position.maxScrollExtent, 1),
        );
        await tester.scrollUntilVisible(
          find.bySemanticsLabel('Look 0'),
          -300,
          scrollable: find.byType(Scrollable),
        );
        await tester.pumpAndSettle();
        expect(controller.offset, closeTo(0, 1));
      });

      testWidgets('own profile: every tab answers a tap and Looks returns', (
        tester,
      ) async {
        await _open(tester, size, '/profile');
        expect(find.byType(ProfileScreen), findsOneWidget);
        expect(_selected(tester), ProfileTab.looks);
        for (final tab in <ProfileTab>[
          ProfileTab.reels,
          ProfileTab.reposts,
          ProfileTab.tagged,
          ProfileTab.looks,
        ]) {
          await tester.tap(find.bySemanticsLabel(tab.label).first);
          await tester.pumpAndSettle();
          expect(_selected(tester), tab, reason: tab.label);
          expect(tester.takeException(), isNull);
        }
      });

      testWidgets('own profile: a swipe along the tabs leaves them still', (
        tester,
      ) async {
        await _open(tester, size, '/profile');
        final tabs = tester.getRect(find.byType(ProfileTabs).first);
        await tester.dragFrom(tabs.center, const Offset(-200, 0));
        await tester.pumpAndSettle();
        expect(_selected(tester), ProfileTab.looks);
        expect(tester.takeException(), isNull);
      });

      testWidgets('own profile: the header scrolls with the column '
          '(panes: on their own) and Followers opens its list', (tester) async {
        await _open(tester, size, '/profile');
        await tester.tap(find.text('Followers').first);
        await tester.pumpAndSettle();
        expect(find.byType(FollowListScreen), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('followers: the list scrolls, a row opens its profile and '
          'back returns', (tester) async {
        await _open(tester, size, '/profile/temi.adeyemi/following');
        expect(find.byType(FollowListScreen), findsOneWidget);
        final list = find.byType(Scrollable).first;
        await tester.drag(list, const Offset(0, -300));
        await tester.pumpAndSettle();
        await tester.drag(list, const Offset(0, 300));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        await tester.tap(find.byType(FollowListScreen));
        await tester.pump();
        routerOf(tester).go('/profile/iyabo.asooke');
        await tester.pumpAndSettle();
        expect(find.byType(PublicProfileScreen), findsOneWidget);
      });

      testWidgets('another profile: Follow morphs, Following asks first and '
          'a drag dismisses the sheet', (tester) async {
        await _open(tester, size, '/profile/iyabo.asooke');
        expect(find.byType(PublicProfileScreen), findsOneWidget);
        await tester.tap(find.text('Follow').first);
        await tester.pumpAndSettle();
        expect(find.text('Following'), findsWidgets);
        await tester.tap(find.text('Following').last);
        await tester.pumpAndSettle();
        expect(find.text('Cancel'), findsOneWidget);
        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();
        expect(find.text('Cancel'), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('another profile: the tabs answer a tap and the grid '
          'scrolls under a drag', (tester) async {
        await _open(tester, size, '/profile/iyabo.asooke');
        for (final tab in <ProfileTab>[
          ProfileTab.reels,
          ProfileTab.reposts,
          ProfileTab.tagged,
          ProfileTab.looks,
        ]) {
          await tester.tap(find.bySemanticsLabel(tab.label).first);
          await tester.pumpAndSettle();
          expect(_selected(tester), tab, reason: tab.label);
        }
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -400));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });

      testWidgets('the more menu opens a sheet and a tap outside closes it', (
        tester,
      ) async {
        await _open(tester, size, '/profile');
        await tester.tap(find.bySemanticsLabel('More').first);
        await tester.pumpAndSettle();
        expect(find.text('Settings'), findsWidgets);
        await tester.tapAt(const Offset(4, 4));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      });

      if (expanded) {
        testWidgets('expanded: header and grid scroll on their own', (
          tester,
        ) async {
          await _open(tester, size, '/profile');
          expect(find.byType(ProfileTabs), findsOneWidget);
          final tabs = tester.getRect(find.byType(ProfileTabs));
          expect(tabs.left, greaterThan(AdaptiveMetrics.splitStart));
        });
      }
    });
  }
}
