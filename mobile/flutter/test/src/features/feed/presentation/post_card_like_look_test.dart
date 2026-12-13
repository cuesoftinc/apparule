import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/presentation/post_feed_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';
import '../../../adaptive/adaptive_helpers.dart' show useWindow;
import '../../ads/ads_serving_test.dart' show post;

void main() {
  testWidgets('a liked post shows the red heart and its count once', (
    tester,
  ) async {
    useWindow(tester, const Size(393, 1400));
    final liked = post.copyWith(liked: true, likeCount: 7);
    await tester.pumpApp(
      SingleChildScrollView(
        child: PostFeedCard(post: liked, ring: StoryRingKind.seen),
      ),
      postRepository: PostRepositoryFake(),
      reducedMotion: true,
    );

    final heart = tester.widget<Icon>(find.byIcon(AppIcons.heartFilled).first);
    final colors = Theme.of(
      tester.element(find.byIcon(AppIcons.heartFilled).first),
    ).extension<AppColors>()!;
    expect(heart.color, colors.stateDanger);
    expect(find.text('7'), findsOneWidget);
    expect(find.textContaining('7 likes'), findsNothing);
  });
}
