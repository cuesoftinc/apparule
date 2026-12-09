import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Reel Grid Tile` Kind axis (277:1143).
enum ReelGridKind { reel, post }

/// The picture grids' one gap: between columns, between rows and under the
/// last row alike (Figma `Grid` frames, 2 px on every platform).
const double photoGridGap = AppSpaceTokens.s2;

/// The picture grids' one tile: width over height of the Figma `Reel Grid
/// Tile` (129.667 by 172), on every screen and window size.
const double photoGridTileAspect = 129.667 / 172;

/// The narrowest a picture grid's tile grows to: the web's 744 tile and
/// Instagram's iPad tile (about 150), so a wider window adds columns and the
/// tile stays near one size.
const double photoGridMinTile = 150;

/// The picture grid's columns across [width]: as many tiles of at least
/// [photoGridMinTile] as fit with [photoGridGap] between them, three on a
/// phone at least.
int photoGridColumns(double width) =>
    ((width + photoGridGap) / (photoGridMinTile + photoGridGap)).floor().clamp(
      3,
      8,
    );

/// A picture grid's delegate: [columns] cells of [photoGridTileAspect] on
/// [photoGridGap] both ways. Only the column count changes with the width.
SliverGridDelegateWithFixedCrossAxisCount photoGridDelegate({
  required int columns,
}) => SliverGridDelegateWithFixedCrossAxisCount(
  crossAxisCount: columns,
  mainAxisSpacing: photoGridGap,
  crossAxisSpacing: photoGridGap,
  childAspectRatio: photoGridTileAspect,
);

/// ReelGridTile — the Figma `Reel Grid Tile` set (277:1143): the tile in the
/// profile and Discover grids. It always fills the grid cell, so the picture
/// meets the cell edges and the grid's gaps are the cell gaps. A Reel shows
/// its view count with a play glyph, a Post its photo; [reposted] adds the
/// small repost glyph on the Reposts tab. [views] arrives formatted. A
/// picker passes [selected]: the chosen tile carries the accent frame inside
/// its edge, so the picture still meets the cell.
class ReelGridTile extends StatelessWidget {
  const ReelGridTile({
    required this.image,
    required this.semanticLabel,
    required this.onPressed,
    this.kind = ReelGridKind.reel,
    this.views,
    this.reposted = false,
    this.selected,
    super.key,
  });

  final ImageProvider<Object>? image;
  final String semanticLabel;
  final VoidCallback? onPressed;
  final ReelGridKind kind;
  final String? views;
  final bool reposted;

  /// Null outside a picker; true draws the accent frame.
  final bool? selected;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.zero,
      semanticLabel: semanticLabel,
      selected: selected,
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
            if (selected ?? false)
              DecoratedBox(
                decoration: BoxDecoration(
                  border: Border.all(color: colors.accentDefault, width: 3),
                ),
              ),
          ],
        );
        return SizedBox.expand(child: stack);
      },
    );
  }
}
