import 'package:apparule/src/core/ui/feed_post.dart';
import 'package:apparule/src/core/ui/feed_post_skeleton.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/features/profile/presentation/profile_tiles.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_body_stage.dart'
    show TryOnStageCard;
import 'package:apparule/src/features/tryon/presentation/try_on_photo.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_view_model.dart'
    show TryOnPhotoPhase;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

/// A skeleton stands exactly where its loaded media lands: the same size and
/// position, so nothing jumps when it arrives. Each case pumps the loading
/// and the loaded state under the same constraints and compares the
/// skeleton's rectangle with the rectangle the loaded media paints.
/// Equal to a hundredth of a point (a 2:3 width is a repeating decimal).
Matcher sameRect(Rect expected) => isA<Rect>()
    .having((r) => r.left, 'left', closeTo(expected.left, 0.01))
    .having((r) => r.top, 'top', closeTo(expected.top, 0.01))
    .having((r) => r.right, 'right', closeTo(expected.right, 0.01))
    .having((r) => r.bottom, 'bottom', closeTo(expected.bottom, 0.01));

void main() {
  /// The rectangle a picture in the server render's own 768 by 1152 ratio
  /// is painted in by the [Image] under [finder].
  Rect painted(WidgetTester tester, Finder finder) {
    final image = tester.widget<Image>(finder);
    final rect = tester.getRect(finder);
    final fitted = applyBoxFit(
      image.fit ?? BoxFit.scaleDown,
      const Size(768, 1152),
      rect.size,
    );
    return Alignment.center.inscribe(fitted.destination, rect);
  }

  Future<Rect> photoStage(
    WidgetTester tester, {
    required TryOnPhotoPhase phase,
    double? height,
    bool cutOut = false,
  }) async {
    final stage = TryOnPhotoStage(
      phase: phase,
      imageUrl: phase == TryOnPhotoPhase.ready ? 'assets/r.png' : null,
      semanticLabel: 'You',
      onTryAgain: () {},
      height: height,
      fit: cutOut ? BoxFit.contain : BoxFit.cover,
      cutOut: cutOut,
    );
    await pumpComponent(
      tester,
      Align(
        alignment: Alignment.topCenter,
        child: height == null ? stage : SizedBox(height: height, child: stage),
      ),
      size: const Size(393, 852),
    );
    // The visible box: the rounded card the sweep (or a picture on the Try
    // On page) is drawn in; a standing Measure portrait has no card.
    final card = find.byType(TryOnStageCard);
    if (card.evaluate().isNotEmpty) return tester.getRect(card);
    return painted(tester, find.byType(Image));
  }

  group('the picture of the look', () {
    testWidgets('Measure: Rendering stands where the portrait lands', (
      tester,
    ) async {
      final skeleton = await photoStage(
        tester,
        phase: TryOnPhotoPhase.rendering,
        height: 560,
        cutOut: true,
      );
      final loaded = await photoStage(
        tester,
        phase: TryOnPhotoPhase.ready,
        height: 560,
        cutOut: true,
      );
      expect(skeleton, sameRect(loaded));
    });

    testWidgets('Measure: the first check stands where the portrait lands', (
      tester,
    ) async {
      await pumpComponent(
        tester,
        const Align(
          alignment: Alignment.topCenter,
          child: SizedBox(height: 560, child: TryOnPhotoBones(height: 560)),
        ),
        size: const Size(393, 852),
      );
      final skeleton = tester.getRect(find.byType(TryOnStageCard));
      final loaded = await photoStage(
        tester,
        phase: TryOnPhotoPhase.ready,
        height: 560,
        cutOut: true,
      );
      expect(skeleton, sameRect(loaded));
    });

    testWidgets('Try On: Rendering stands where the picture lands', (
      tester,
    ) async {
      final skeleton = await photoStage(
        tester,
        phase: TryOnPhotoPhase.rendering,
      );
      final loaded = await photoStage(tester, phase: TryOnPhotoPhase.ready);
      expect(skeleton, sameRect(loaded));
    });
  });

  testWidgets('feed: the photo skeleton is the loaded photo', (tester) async {
    await pumpComponent(
      tester,
      const SingleChildScrollView(child: FeedPostSkeleton()),
      size: const Size(390, 900),
      alignment: Alignment.topCenter,
    );
    final skeleton = tester.getRect(
      find.byWidgetPredicate(
        (w) => w is Skeleton && w.kind == SkeletonKind.photo,
      ),
    );
    await pumpComponent(
      tester,
      SingleChildScrollView(
        child: FeedPost(
          authorName: 'Maison Adaora',
          authorSubtitle: 'Lagos',
          media: const ColoredBox(
            key: Key('media'),
            color: Color(0xFF888888),
          ),
          caption: 'Ivory mermaid gown',
          age: '2 days ago',
          likeCount: '18',
          onLike: () {},
          onSave: () {},
        ),
      ),
      size: const Size(390, 900),
      alignment: Alignment.topCenter,
    );
    expect(skeleton, sameRect(tester.getRect(find.byKey(const Key('media')))));
  });

  testWidgets('profile grid: a skeleton tile is a loaded tile', (
    tester,
  ) async {
    await pumpComponent(
      tester,
      const CustomScrollView(slivers: <Widget>[ProfileTilesSkeleton()]),
      size: const Size(390, 900),
    );
    final skeleton = tester.getRect(find.byType(Skeleton).first);
    await pumpComponent(
      tester,
      CustomScrollView(
        slivers: <Widget>[
          SliverGrid(
            gridDelegate: photoGridDelegate(columns: 3),
            delegate: SliverChildBuilderDelegate(
              childCount: 6,
              (context, index) => ReelGridTile(
                image: null,
                semanticLabel: 'Look $index',
                kind: ReelGridKind.post,
                onPressed: () {},
              ),
            ),
          ),
        ],
      ),
      size: const Size(390, 900),
    );
    expect(skeleton, sameRect(tester.getRect(find.byType(ReelGridTile).first)));
  });
}
