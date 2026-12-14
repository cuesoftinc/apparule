import 'dart:async';

import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/post_feed_card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pending_morph.dart';
import '../../../../helpers/pump_app.dart';
import '../../../adaptive/adaptive_helpers.dart' show useWindow;
import '../../ads/ads_serving_test.dart' show post;

/// The server never answers: the card must already show the like, its count
/// and the save, on the first frame after the tap (the CLASS 2 recipe).
class _NeverAnswers extends PostRepositoryFake {
  _NeverAnswers() : super(now: () => DateTime.utc(2026, 7, 22, 12));

  final Completer<Post> _never = Completer<Post>();

  @override
  Future<Post> setLiked(String id, {required bool on}) => _never.future;

  @override
  Future<Post> setSaved(String id, {required bool on}) => _never.future;
}

void main() {
  testWidgets('the like colours and counts one frame after the tap, while '
      'the request is still out', (tester) async {
    useWindow(tester, const Size(393, 1400));
    await tester.pumpApp(
      SingleChildScrollView(
        child: PostFeedCard(post: post, ring: StoryRingKind.seen),
      ),
      postRepository: _NeverAnswers(),
      reducedMotion: true,
    );
    final semantics = tester.ensureSemantics();
    expect(find.bySemanticsLabel('Like'), findsWidgets);
    expect(find.bySemanticsLabel('Unlike'), findsNothing);

    await expectMorphsWhilePending(
      tester,
      trigger: find.bySemanticsLabel('Like').first,
      expectMorphed: () {
        expect(find.bySemanticsLabel('Unlike'), findsWidgets);
        expect(find.bySemanticsLabel('Like'), findsNothing);
      },
    );
    semantics.dispose();
  });

  testWidgets('the save flips one frame after the tap, while the request is '
      'still out', (tester) async {
    useWindow(tester, const Size(393, 1400));
    await tester.pumpApp(
      SingleChildScrollView(
        child: PostFeedCard(post: post, ring: StoryRingKind.seen),
      ),
      postRepository: _NeverAnswers(),
      reducedMotion: true,
    );
    final semantics = tester.ensureSemantics();
    final before = find.bySemanticsLabel(RegExp('^Save'));
    expect(before, findsWidgets);

    await expectMorphsWhilePending(
      tester,
      trigger: before.first,
      expectMorphed: () =>
          expect(find.bySemanticsLabel(RegExp('^Unsave')), findsWidgets),
    );
    semantics.dispose();
  });
}
