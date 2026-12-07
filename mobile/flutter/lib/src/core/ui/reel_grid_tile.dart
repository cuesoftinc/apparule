import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Reel Grid Tile` Kind axis (277:1143).
enum ReelGridKind { reel, post }

/// The photo grids' one gap: between columns, between rows and under the
/// last row alike (Figma `Grid` frames, 2 px on every platform).
const double photoGridGap = AppSpaceTokens.s2;

/// A photo grid's delegate: [columns] cells on [photoGridGap] both ways, sized
/// by exactly one of [tileHeight] (a fixed row height) or [aspectRatio]
/// (cell width over height).
SliverGridDelegateWithFixedCrossAxisCount photoGridDelegate({
  required int columns,
  double? tileHeight,
  double? aspectRatio,
}) {
  assert(
    (tileHeight == null) != (aspectRatio == null),
    'Give a photo grid a tileHeight or an aspectRatio, not both or neither.',
  );
  return SliverGridDelegateWithFixedCrossAxisCount(
    crossAxisCount: columns,
    mainAxisSpacing: photoGridGap,
    crossAxisSpacing: photoGridGap,
    mainAxisExtent: tileHeight,
    childAspectRatio: aspectRatio ?? 1,
  );
}

/// The cell width of [columns] across [width] on [photoGridGap].
double photoGridCellWidth(double width, int columns) =>
    (width - (columns - 1) * photoGridGap) / columns;

/// ReelGridTile — the Figma `Reel Grid Tile` set (277:1143): the tile in the
/// profile and Discover grids. It always fills the grid cell, so the picture
/// meets the cell edges and the grid's gaps are the cell gaps. A Reel shows
/// its view count with a play glyph, a Post its photo; [reposted] adds the
/// small repost glyph on the Reposts tab. [views] arrives formatted.
class ReelGridTile extends StatelessWidget {
  const ReelGridTile({
    required this.image,
    required this.semanticLabel,
    required this.onPressed,
    this.kind = ReelGridKind.reel,
    this.views,
    this.reposted = false,
    super.key,
  });

  final ImageProvider<Object>? image;
  final String semanticLabel;
  final VoidCallback? onPressed;
  final ReelGridKind kind;
  final String? views;
  final bool reposted;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.zero,
      semanticLabel: semanticLabel,
      builder: (context, state) {
        final stack = Stack(
          fit: StackFit.expand,
          children: <Widget>[
            AppPhoto(image: image),
            if (kind == ReelGridKind.reel && views != null)
              Positioned(
                left: AppSpaceTokens.s6,
                bottom: AppSpaceTokens.s6,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(AppIcons.play, size: 14, color: colors.textOnMedia),
                    const SizedBox(width: 2),
                    Text(
                      views!,
                      style: context.appType.count.copyWith(
                        color: colors.textOnMedia,
                      ),
                    ),
                  ],
                ),
              ),
            if (reposted)
              Positioned(
                top: AppSpaceTokens.s6,
                right: AppSpaceTokens.s6,
                child: Icon(
                  AppIcons.repost,
                  size: 16,
                  color: colors.textOnMedia,
                ),
              ),
          ],
        );
        return SizedBox.expand(child: stack);
      },
    );
  }
}
