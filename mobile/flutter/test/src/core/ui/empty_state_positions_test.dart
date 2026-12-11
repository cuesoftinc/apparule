import 'dart:async';
import 'dart:math' as math;

import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/floating_glass.dart';
import 'package:apparule/src/core/ui/app_composer.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/data/feed_repository.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/comment.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/comments_screen.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository_fake.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:apparule/src/features/orders/data/order_repository_fake.dart';
import 'package:apparule/src/features/profile/data/notification_repository_fake.dart';
import 'package:apparule/src/features/reels/data/reel_repository.dart';
import 'package:apparule/src/features/reels/data/reel_repository_fake.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/boot_app.dart';
import '../../../helpers/reduced_motion.dart';
import '../../../helpers/state_message_height.dart';

/// Where each screen draws its empty state, against the Figma `Empty State`
/// instance on the same frame (393 x 852 iOS, 412 x 915 Android): the state's
/// horizontal centre and its place. The height is the one the type tokens give
/// the copy it shows, not the Figma 272, 251, 216 or 195. The place follows
/// how the screen lays the state out: [_Place.top] keeps the Figma top (a state
/// under a header or a tray), [_Place.centre] keeps the Figma centre, and
/// [_Place.tab] keeps it moved by half of how far the floating bar's floor
/// moved from the Figma one, for the tab screens that centre the state in the
/// gap above the bar.
typedef _Figma = ({double ios, double android, double height, _Place place});

enum _Place { top, centre, tab }

/// The search field and folder switch of Inbox, Requests and New Message take
/// the 12 item gap above, between and below (8 and 8 in Figma): the gap under
/// them is 8 shorter, so the centred state sits 4 lower.
const double _controlsRise = 4;

const _Figma _following = (
  ios: 352,
  android: 322,
  height: 272,
  place: _Place.top,
);
const _Figma _orders = (
  ios: 318,
  android: 341.5,
  height: 272,
  place: _Place.tab,
);
const _Figma _notifications = (
  ios: 316,
  android: 339.5,
  height: 216,
  place: _Place.tab,
);
const _Figma _discover = (
  ios: 332.5,
  android: 354,
  height: 251,
  place: _Place.tab,
);
const _Figma _request = (
  ios: 325,
  android: 343.5,
  height: 272,
  place: _Place.centre,
);
const _Figma _inbox = (
  ios: 348 + _controlsRise,
  android: 371.5 + _controlsRise,
  height: 272,
  place: _Place.tab,
);
const _Figma _requests = (
  ios: 376 + _controlsRise,
  android: 399.5 + _controlsRise,
  height: 216,
  place: _Place.tab,
);
const _Figma _newMessage = (
  ios: 395.5 + _controlsRise,
  android: 414 + _controlsRise,
  height: 195,
  place: _Place.centre,
);
const _Figma _reels = (ios: 256, android: 288, height: 272, place: _Place.top);
const _Figma _postGone = (
  ios: 272,
  android: 304,
  height: 272,
  place: _Place.top,
);
const _Figma _orderGone = (
  ios: 325,
  android: 343.5,
  height: 272,
  place: _Place.centre,
);

/// The floor of the gap a tab screen centres its state in: 24 above the
/// floating bar, which is [AppLayoutTokens.barHeight] tall and sits at
/// `floatingBarRestOffset` over the system inset on the screen's foot.
double _barFloor(bool ios) {
  final screen = ios ? 852.0 : 915.0;
  final inset = ios ? 34.0 : 16.0;
  return screen -
      math.max(
        AppLayoutTokens.barBottom,
        inset - AppLayoutTokens.barSafeOverlap,
      ) -
      AppLayoutTokens.barHeight -
      AppSpaceTokens.s24;
}

/// The same floor in the Figma frames, 26 up on the 34 dp home inset under a
/// 64 high pill on iOS, and 811 on Android.
double _figmaBarFloor(bool ios) => ios ? 738 : 811;

/// The gap's floor on Android once the pill floats: 24 above its top, the
/// Figma floor moved up by the pill's rise over the docked bar.
final double _androidPillFloor = _barFloor(false);

class _EmptyAssetBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    throw FlutterError('Unable to load asset: $key');
  }
}

class _Feed implements FeedRepository {
  @override
  Future<List<FeedItem>> following({int page = 0}) async => const <FeedItem>[];
  @override
  Future<List<FeedItem>> forYou({int page = 0}) async => const <FeedItem>[];
}

class _Posts extends PostRepositoryFake {
  @override
  Future<List<Post>> postsBy(String username) async => const <Post>[];
  @override
  Future<List<Post>> savedPosts() async => const <Post>[];
  @override
  Future<List<PostComment>> comments(String postId) async =>
      const <PostComment>[];
}

class _Conv extends ConversationRepositoryFake {
  @override
  Future<List<ConversationSummary>> inbox() async =>
      const <ConversationSummary>[];
  @override
  Future<List<ConversationSummary>> requests() async =>
      const <ConversationSummary>[];
  @override
  Future<List<MessagePerson>> people(String query) async =>
      const <MessagePerson>[];
}

Future<void> _loadFonts() async {
  const faces = <String, List<String>>{
    'Space Grotesk': <String>[
      'assets/fonts/SpaceGrotesk-Medium.ttf',
      'assets/fonts/SpaceGrotesk-Bold.ttf',
    ],
    'Plus Jakarta Sans': <String>[
      'assets/fonts/PlusJakartaSans-Regular.ttf',
      'assets/fonts/PlusJakartaSans-SemiBold.ttf',
      'assets/fonts/PlusJakartaSans-Bold.ttf',
    ],
  };
  for (final MapEntry(:key, :value) in faces.entries) {
    final loader = FontLoader(key);
    for (final asset in value) {
      loader.addFont(rootBundle.load(asset));
    }
    await loader.load();
  }
}

/// The Figma frame as a view: the status bar and home zone of each platform.
/// [bottom] is the system inset under the frame.
void _frame(WidgetTester tester, {required bool ios, double? bottom}) {
  disableTestAnimations(tester);
  if (ios) debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
  final top = ios ? 54.0 : 24.0;
  final inset = bottom ?? (ios ? 34.0 : 16.0);
  tester.view
    ..physicalSize = ios ? const Size(393, 852) : const Size(412, 915)
    ..devicePixelRatio = 1
    ..padding = FakeViewPadding(top: top, bottom: inset)
    ..viewPadding = FakeViewPadding(top: top, bottom: inset);
  addTearDown(tester.view.reset);
}

/// A widget test that puts the platform override back before the binding
/// checks its invariants.
void _screen(String name, Future<void> Function(WidgetTester) body) =>
    testWidgets(name, (tester) async {
      try {
        await body(tester);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

void _expectAt(WidgetTester tester, bool ios, _Figma figma) {
  final found = find.byType(StateMessage);
  expect(found, findsOneWidget);
  final rect = tester.getRect(found);
  final top = ios ? figma.ios : figma.android;
  switch (figma.place) {
    case _Place.top:
      expect(rect.top, closeTo(top, 2), reason: 'top of the state');
    case _Place.centre:
      expect(
        rect.center.dy,
        closeTo(top + figma.height / 2, 2),
        reason: 'centre of the state',
      );
    case _Place.tab:
      expect(
        rect.center.dy,
        closeTo(
          top + figma.height / 2 + (_barFloor(ios) - _figmaBarFloor(ios)) / 2,
          2,
        ),
        reason: 'centre of the state in the gap above the bar',
      );
  }
  expect(
    rect.height,
    closeTo(stateMessageHeightFor(tester), 0.5),
    reason: 'height',
  );
  expect(rect.center.dx, closeTo(ios ? 196.5 : 206, 0.5), reason: 'centre');
}

/// A tab screen's state: the Figma position on iOS; on Android the Figma
/// frame's strip (its centre doubled less the Figma floor, 24 above the docked
/// bar) with the floor moved to 24 above the floating pill.
void _expectTabAt(WidgetTester tester, bool ios, _Figma figma) {
  if (ios) {
    _expectAt(tester, ios, figma);
    return;
  }
  final rect = tester.getRect(find.byType(StateMessage));
  final centre = figma.android + figma.height / 2;
  final strip = 2 * centre - _figmaBarFloor(false);
  final pill = find.byType(FloatingGlass);
  final floor = pill.evaluate().isEmpty
      ? _androidPillFloor
      : tester.getRect(pill).top - AppSpaceTokens.s24;
  expect(
    rect.center.dy,
    closeTo((strip + floor) / 2, 2),
    reason: 'middle of the gap above the floating pill',
  );
  expect(rect.bottom, lessThanOrEqualTo(floor));
  expect(
    rect.height,
    closeTo(stateMessageHeightFor(tester), 0.5),
    reason: 'height',
  );
}

/// The state's middle is the middle of the strip from [stripTop] (the foot of
/// the header, chips or search above it) to the top of the tab bar.
void _expectInGap(WidgetTester tester, double stripTop) {
  final rect = tester.getRect(find.byType(StateMessage));
  expect(
    rect.center.dy,
    closeTo((stripTop + _barFloor(true)) / 2, 1),
    reason: 'middle of the gap above the tab bar',
  );
  expect(
    rect.bottom,
    lessThanOrEqualTo(_barFloor(true)),
    reason: 'clear of the bar',
  );
}

void main() {
  setUpAll(_loadFonts);
  for (final ios in <bool>[true, false]) {
    final tag = ios ? 'iOS' : 'Android';

    Future<void> boot(
      WidgetTester tester, {
      double? bottom,
      OrderRepositoryFake? orders,
      NotificationRepositoryFake? notifications,
      MeasurementRepositoryFake? measurements,
      FeedRepository? feed,
      PostRepositoryFake? posts,
      ConversationRepository? conversations,
      ReelRepository? reels,
    }) async {
      _frame(tester, ios: ios, bottom: bottom);
      await pumpBootedApp(
        tester,
        authRepository: AuthRepositoryFake(
          initialSession: AuthRepositoryFake.seedSession,
        ),
        orderRepository: orders,
        notificationRepository: notifications,
        measurementRepository: measurements,
        feedRepository: feed,
        postRepository: posts,
        conversationRepository: conversations,
        reelRepository: reels,
      );
    }

    _screen('$tag Feed Following and For You', (tester) async {
      await boot(tester, feed: _Feed());
      _expectAt(tester, ios, _following);
      await tester.tap(find.text('For You').first);
      await tester.pumpAndSettle();
      _expectAt(tester, ios, _following);
    });

    _screen('$tag Orders', (tester) async {
      await boot(
        tester,
        orders: OrderRepositoryFake(bundle: _EmptyAssetBundle()),
      );
      routerOf(tester).go(const OrdersRoute().location);
      await tester.pumpAndSettle();
      _expectTabAt(tester, ios, _orders);
      if (ios) _expectInGap(tester, 170);
    });

    _screen('$tag Notifications', (tester) async {
      await boot(
        tester,
        notifications: NotificationRepositoryFake(bundle: _EmptyAssetBundle()),
      );
      unawaited(routerOf(tester).push(const NotificationsRoute().location));
      await tester.pumpAndSettle();
      _expectTabAt(tester, ios, _notifications);
      if (ios) _expectInGap(tester, 110);
    });

    _screen('$tag Discover no results', (tester) async {
      await boot(tester);
      routerOf(tester).go(const ExploreRoute().location);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'zzzz');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
      _expectTabAt(tester, ios, _discover);
      if (ios) _expectInGap(tester, 178);
    });

    _screen('$tag Request an Outfit step 1', (tester) async {
      await boot(
        tester,
        measurements: MeasurementRepositoryFake(bundle: _EmptyAssetBundle()),
      );
      routerOf(
        tester,
      ).go(const RequestRoute(postId: 'post-adaora-ivory-mermaid').location);
      await tester.pumpAndSettle();
      _expectAt(tester, ios, _request);
      expect(find.text('Continue'), findsNothing);
    });

    _screen('$tag Inbox and Message Requests', (tester) async {
      await boot(tester, conversations: _Conv());
      routerOf(tester).go(const MessagesRoute().location);
      await tester.pumpAndSettle();
      _expectTabAt(tester, ios, _inbox);
      await tester.tap(find.text('Requests'));
      await tester.pumpAndSettle();
      _expectTabAt(tester, ios, _requests);
    });

    _screen('$tag New Message', (tester) async {
      await boot(tester, conversations: _Conv());
      unawaited(routerOf(tester).push(const NewMessageRoute().location));
      await tester.pumpAndSettle();
      _expectAt(tester, ios, _newMessage);
    });

    _screen('$tag Reels Following', (tester) async {
      await boot(tester, reels: ReelRepositoryFake(states: true));
      routerOf(tester).go(const ReelsRoute().location);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.text('Following').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      if (find.text('Try Again').evaluate().isNotEmpty) {
        await tester.tap(find.text('Try Again'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
      }
      _expectAt(tester, ios, _reels);
    });

    _screen('$tag Post not available', (tester) async {
      await boot(tester);
      unawaited(
        routerOf(tester).push(const PostDetailRoute(id: 'missing').location),
      );
      await tester.pumpAndSettle();
      _expectAt(tester, ios, _postGone);
    });

    _screen('$tag Order not available', (tester) async {
      await boot(tester);
      unawaited(
        routerOf(tester).push(const OrderDetailRoute(id: 'missing').location),
      );
      await tester.pumpAndSettle();
      _expectAt(tester, ios, _orderGone);
      expect(find.text('You can’t view this order'), findsOneWidget);
      expect(find.text('Back to Orders'), findsOneWidget);
    });

    _screen('$tag Comments sheet', (tester) async {
      // The Figma sheet stands on a 24 dp safe area.
      await boot(tester, bottom: 24, posts: _Posts());
      unawaited(
        routerOf(tester).push(
          const PostCommentsRoute(id: 'post-adaora-ivory-mermaid').location,
        ),
      );
      await tester.pumpAndSettle();
      // The floating composer leaves the panel whole: the state centres in
      // it and stands clear of the composer.
      final rect = tester.getRect(find.byType(StateMessage));
      final panel = tester.getRect(find.byType(CommentsPanel));
      expect(rect.center.dy, closeTo(panel.center.dy, 2), reason: 'centre');
      expect(
        rect.bottom,
        lessThanOrEqualTo(tester.getRect(find.byType(AppComposer)).top),
      );
      expect(rect.height, closeTo(stateMessageHeightFor(tester), 0.5));
      expect(rect.center.dx, closeTo(ios ? 196.5 : 206, 0.5));
    });

    _screen('$tag Profile tab centres under the tabs', (tester) async {
      await boot(tester, posts: _Posts());
      routerOf(tester).go(const ProfileRoute().location);
      await tester.pumpAndSettle();
      // The State area runs from under the tabs to the floor above the tab
      // bar, which floats.
      final tabsBottom = tester.getRect(find.byType(ProfileTabs).first).bottom;
      final bottom = _barFloor(ios);
      final rect = tester.getRect(find.byType(StateMessage));
      expect(rect.center.dy, closeTo((tabsBottom + bottom) / 2, 2));
    });
  }
}
