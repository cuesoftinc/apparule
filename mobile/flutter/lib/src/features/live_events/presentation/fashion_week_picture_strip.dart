import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/photo_viewer.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart'
    show portraitCardAspect;
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart';
import 'package:material_ui/material_ui.dart';

/// The strip of a fashion week's show pictures under its caption (R55): the
/// runway, front row, photographers' pit and backstage as thumbnails of one
/// 3:4 shape. A tap opens them full screen at the one tapped, with a swipe to
/// the next. Only the slots the week has are drawn, and none draws nothing.
class FashionWeekPictureStrip extends StatelessWidget {
  const FashionWeekPictureStrip({required this.pictures, super.key});

  final List<FashionWeekPicture> pictures;

  @override
  Widget build(BuildContext context) {
    if (pictures.isEmpty) return const SizedBox.shrink();
    final l10n = context.l10n;
    final radius = BorderRadius.circular(context.appRadii.md);
    final images = <ImageProvider<Object>>[
      for (final p in pictures) seedMediaImage(p.url, width: ImageWidth.screen),
    ];
    return Padding(
      padding: const EdgeInsets.only(top: AppSpaceTokens.s12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
        child: LiveCardBox(
          child: Semantics(
            container: true,
            label: l10n.fashionWeekPicturesLabel,
            child: SizedBox(
              height: _tileWidth / portraitCardAspect,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: pictures.length,
                separatorBuilder: (context, index) =>
                    const SizedBox(width: AppSpaceTokens.s8),
                itemBuilder: (context, i) => SizedBox(
                  width: _tileWidth,
                  child: AppTapArea(
                    radius: radius,
                    semanticLabel: _label(l10n, pictures[i].kind),
                    onPressed: () => unawaited(
                      showPhotoViewer(context, photos: images, initial: i),
                    ),
                    builder: (context, state) => ClipRRect(
                      borderRadius: radius,
                      child: AspectRatio(
                        aspectRatio: portraitCardAspect,
                        child: AppPhoto(image: images[i]),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

const double _tileWidth = 96;

/// The strip while the week loads: the same padding, box and four 3:4 tiles.
class FashionWeekPictureStripSkeleton extends StatelessWidget {
  const FashionWeekPictureStripSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final radius = context.appRadii.md;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s16,
        AppSpaceTokens.s12,
        AppSpaceTokens.s16,
        0,
      ),
      child: LiveCardBox(
        child: SizedBox(
          height: _tileWidth / portraitCardAspect,
          child: ListView(
            scrollDirection: Axis.horizontal,
            physics: const NeverScrollableScrollPhysics(),
            children: <Widget>[
              for (var i = 0; i < 4; i++) ...<Widget>[
                if (i > 0) const SizedBox(width: AppSpaceTokens.s8),
                SizedBox(
                  width: _tileWidth,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(radius),
                    child: const Skeleton(kind: SkeletonKind.media),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// The slot's name as people read it.
String _label(AppLocalizations l10n, FashionWeekPictureKind kind) =>
    switch (kind) {
      FashionWeekPictureKind.runway => l10n.fashionWeekPictureRunway,
      FashionWeekPictureKind.frontRow => l10n.fashionWeekPictureFrontRow,
      FashionWeekPictureKind.pit => l10n.fashionWeekPicturePit,
      FashionWeekPictureKind.backstage => l10n.fashionWeekPictureBackstage,
    };
