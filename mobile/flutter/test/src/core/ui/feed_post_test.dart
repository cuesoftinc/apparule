import 'package:apparule/src/core/ui/feed_post.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  Future<void> pumpPost(WidgetTester tester, {String? likedLine}) =>
      pumpComponent(
        tester,
        SingleChildScrollView(
          child: FeedPost(
            authorName: 'Maison Adaora',
            authorSubtitle: 'Lagos',
            media: const ColoredBox(color: Color(0xFF888888)),
            caption: 'Ivory mermaid gown',
            age: '2 days ago',
            likeCount: '18',
            likedLine: likedLine,
            onLike: () {},
            onSave: () {},
          ),
        ),
        size: const Size(390, 900),
      );

  testWidgets(
    'the header is a 32 photo in a 40 ring in a 44 target on the 16 margin',
    (
      tester,
    ) async {
      await pumpPost(tester);
      final ring = tester.getRect(find.byType(StoryRing));
      expect(ring.size, const Size.square(44));
      expect(ring.left, FeedPost.sideMargin - 2);
      expect(
        tester.widget<StoryRing>(find.byType(StoryRing)).size,
        StoryRingSize.post,
      );
    },
  );

  testWidgets('the liked line shows only when given', (tester) async {
    await pumpPost(tester);
    expect(find.text('18 likes'), findsNothing);
    await pumpPost(tester, likedLine: '18 likes');
    expect(find.text('18 likes'), findsOneWidget);
    final line = tester.getTopLeft(find.text('18 likes'));
    expect(line.dx, FeedPost.sideMargin);
  });
}
