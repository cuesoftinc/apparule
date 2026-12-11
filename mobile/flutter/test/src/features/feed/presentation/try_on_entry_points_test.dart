import 'package:apparule/src/core/ui/reel_player.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/core/ui/try_on_pill.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/post_feed_card.dart';
import 'package:apparule/src/features/reels/data/reel_json.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

Post _post({required bool tryOnReady}) => Post(
  id: 'post-1',
  designer: const PostDesigner(
    id: 'd-1',
    username: 'ade.couture',
    displayName: 'Ade Couture',
  ),
  caption: 'Ankara gown',
  styleTags: const <String>[],
  media: const <PostMedia>[
    PostMedia(url: '/social/looks/adaora-ivory-mermaid.jpg', altText: 'Look'),
  ],
  likeCount: 3,
  commentCount: 1,
  createdAt: DateTime(2026, 12),
  currency: 'NGN',
  basePriceCents: 1000000,
  tryOnReady: tryOnReady,
);

Future<void> _card(WidgetTester tester, Post post) async {
  tester.view
    ..physicalSize = const Size(393, 1400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    SingleChildScrollView(
      child: PostFeedCard(post: post, ring: StoryRingKind.seen),
    ),
    reducedMotion: true,
  );
  await tester.pump(const Duration(milliseconds: 100));
}

Future<void> _reel(
  WidgetTester tester, {
  required VoidCallback? onTryOn,
}) async {
  tester.view
    ..physicalSize = const Size(393, 852)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    SizedBox(
      width: 393,
      height: 852,
      child: ReelPlayer(
        video: const ColoredBox(color: Color(0xFF8E9AB5)),
        authorName: 'Ade Couture',
        authorImage: null,
        caption: 'Walking the look',
        audioLabel: 'Original audio',
        lookLabel: 'Ankara Gown · ₦10,000',
        onTryOn: onTryOn,
      ),
    ),
    reducedMotion: true,
  );
  await tester.pump();
}

void main() {
  group('the feed card Try On action', () {
    testWidgets('shows when the post is try_on_ready', (tester) async {
      await _card(tester, _post(tryOnReady: true));
      expect(find.bySemanticsLabel('Try on'), findsOneWidget);
    });

    testWidgets('is absent when it is not', (tester) async {
      await _card(tester, _post(tryOnReady: false));
      expect(find.bySemanticsLabel('Try on'), findsNothing);
    });
  });

  group('the Reels Try On pill', () {
    testWidgets('sits beside the look tag when ready, and taps through', (
      tester,
    ) async {
      var taps = 0;
      await _reel(tester, onTryOn: () => taps++);
      expect(find.byType(TryOnPill), findsOneWidget);
      expect(find.text('Try On'), findsOneWidget);
      expect(find.text('Ankara Gown · ₦10,000'), findsOneWidget);
      await tester.tap(find.byType(TryOnPill));
      expect(taps, 1);
    });

    testWidgets('is absent when the 3D garment is not ready', (tester) async {
      await _reel(tester, onTryOn: null);
      expect(find.byType(TryOnPill), findsNothing);
      expect(find.text('Ankara Gown · ₦10,000'), findsOneWidget);
    });
  });

  group('try_on_ready in the payloads', () {
    test('a Reel reads it, and defaults to off', () {
      final json = <String, dynamic>{
        'id': 'r-1',
        'designer': <String, dynamic>{
          'id': 'd',
          'username': 'ade',
          'display_name': 'Ade',
        },
        'created_at': '2026-12-05T08:00:00Z',
      };
      expect(reelFromJson(json).tryOnReady, isFalse);
      expect(
        reelFromJson(<String, dynamic>{
          ...json,
          'try_on_ready': true,
        }).tryOnReady,
        isTrue,
      );
    });
  });
}
