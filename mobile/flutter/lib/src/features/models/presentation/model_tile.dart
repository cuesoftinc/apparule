import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/media_overlay.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart'
    show photoGridDelegate;
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:material_ui/material_ui.dart';

/// How many columns of tiles fit [width]: at least three, one more for each
/// further 150 px; the tile shape never changes (R34).
int modelColumns(double width) => (width / 150).floor().clamp(3, 8);

/// What one model tile shows and does.
class ModelTileData {
  const ModelTileData({
    required this.title,
    this.meta,
    this.imageUrl,
    this.badge,
    this.onPressed,
    this.onRemove,
    this.removeLabel,
  });

  final String title;
  final String? meta;
  final String? imageUrl;
  final String? badge;
  final VoidCallback? onPressed;

  /// Draws a remove dot at the top-right (the editor's portfolio).
  final VoidCallback? onRemove;
  final String? removeLabel;
}

/// The model grids: tiles of the one picture-grid shape on its 2 px gap, as
/// many columns as the width holds. [tiles] null draws [skeletonCount]
/// loading tiles in the same grid. Scrolls itself unless [shrinkWrap].
class ModelTiles extends StatelessWidget {
  const ModelTiles({
    this.tiles,
    this.skeletonCount = 6,
    this.shrinkWrap = false,
    this.padding = EdgeInsets.zero,
    super.key,
  });

  final List<ModelTileData>? tiles;
  final int skeletonCount;

  /// Sized by its tiles inside a scrolling page, not scrolling itself.
  final bool shrinkWrap;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => GridView.builder(
      shrinkWrap: shrinkWrap,
      padding: padding,
      physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      gridDelegate: photoGridDelegate(
        columns: modelColumns(box.maxWidth - padding.horizontal),
      ),
      itemCount: tiles?.length ?? skeletonCount,
      itemBuilder: (context, index) {
        final tile = tiles?[index];
        if (tile == null) return const SkeletonFill();
        return ModelTile(
          title: tile.title,
          meta: tile.meta,
          imageUrl: tile.imageUrl,
          badge: tile.badge,
          onPressed: tile.onPressed,
          onRemove: tile.onRemove,
          removeLabel: tile.removeLabel,
        );
      },
    ),
  );
}

/// A 3:4 portrait tile: a model's cover, a portfolio walk or shoot, or a
/// tagged look, with a [title] and [meta] over the bottom of the picture.
class ModelTile extends StatelessWidget {
  const ModelTile({
    required this.title,
    required this.onPressed,
    this.imageUrl,
    this.meta,
    this.badge,
    this.onRemove,
    this.removeLabel,
    super.key,
  });

  final String title;
  final String? meta;
  final String? imageUrl;

  /// A small chip at the top-left (for example "Not booking").
  final String? badge;
  final VoidCallback? onPressed;
  final VoidCallback? onRemove;
  final String? removeLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    const radius = BorderRadius.zero;
    return AppTapArea(
      onPressed: onPressed,
      radius: radius,
      semanticLabel: meta == null ? title : '$title, $meta',
      builder: (context, state) => ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            AppPhoto(
              image: seedMediaImageOrNull(imageUrl, width: ImageWidth.tile),
            ),
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 96,
              child: MediaOverlay(kind: MediaOverlayKind.fadeBottom),
            ),
            if (badge case final badge?)
              PositionedDirectional(
                start: AppSpaceTokens.s8,
                top: AppSpaceTokens.s8,
                child: Container(
                  height: 24,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpaceTokens.s8,
                  ),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colors.overlayScrim,
                    borderRadius: BorderRadius.circular(context.appRadii.full),
                  ),
                  child: Text(
                    badge,
                    maxLines: 1,
                    style: type.label.copyWith(color: colors.textOnMedia),
                  ),
                ),
              ),
            if (onRemove != null)
              PositionedDirectional(
                top: AppSpaceTokens.s8,
                end: AppSpaceTokens.s8,
                child: AppTapArea(
                  onPressed: onRemove,
                  radius: BorderRadius.circular(context.appRadii.full),
                  semanticLabel: removeLabel,
                  builder: (context, state) => Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: colors.overlayScrim,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      AppIcons.close,
                      size: AppIconTokens.small,
                      color: colors.textOnMedia,
                    ),
                  ),
                ),
              ),
            Positioned(
              left: 10,
              right: 10,
              bottom: 10,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.name.copyWith(color: colors.textOnMedia),
                  ),
                  if (meta case final meta?)
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.caption.copyWith(color: colors.textOnMedia),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// [count] loading tiles in the grid [ModelTile]s fill.
class ModelGridSkeleton extends StatelessWidget {
  const ModelGridSkeleton({this.count = 6, this.shrinkWrap = true, super.key});

  final int count;
  final bool shrinkWrap;

  @override
  Widget build(BuildContext context) =>
      ModelTiles(shrinkWrap: shrinkWrap, skeletonCount: count);
}
