import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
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

/// The model grids: tiles of the one picture-grid shape on its 2 px gap, as
/// many columns as the width holds. Scrolls itself unless [shrinkWrap].
class ModelGrid extends StatelessWidget {
  const ModelGrid({
    required this.itemCount,
    required this.itemBuilder,
    this.shrinkWrap = false,
    this.padding = EdgeInsets.zero,
    super.key,
  });

  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

  /// Sized by its tiles inside a scrolling page, not scrolling itself.
  final bool shrinkWrap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => GridView.builder(
      shrinkWrap: shrinkWrap,
      padding: padding,
      physics: shrinkWrap ? const NeverScrollableScrollPhysics() : null,
      gridDelegate: photoGridDelegate(
        columns: modelColumns(box.maxWidth - padding.horizontal),
      ),
      itemCount: itemCount,
      itemBuilder: itemBuilder,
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
    super.key,
  });

  final String title;
  final String? meta;
  final String? imageUrl;

  /// A small chip at the top-left (for example "Not booking").
  final String? badge;
  final VoidCallback? onPressed;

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
            AppPhoto(image: seedMediaImageOrNull(imageUrl)),
            const Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              height: 96,
              child: MediaOverlay(kind: MediaOverlayKind.fadeBottom),
            ),
            if (badge case final badge?)
              Positioned(
                left: AppSpaceTokens.s8,
                top: AppSpaceTokens.s8,
                child: Container(
                  height: 24,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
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

/// One loading tile: the same 3:4 cell and corners as [ModelTile].
class ModelTileSkeleton extends StatelessWidget {
  const ModelTileSkeleton({super.key});

  @override
  Widget build(BuildContext context) => const SkeletonFill();
}

/// [count] loading tiles in the grid [ModelTile]s fill.
class ModelGridSkeleton extends StatelessWidget {
  const ModelGridSkeleton({this.count = 6, this.shrinkWrap = true, super.key});

  final int count;
  final bool shrinkWrap;

  @override
  Widget build(BuildContext context) => ModelGrid(
    shrinkWrap: shrinkWrap,
    itemCount: count,
    itemBuilder: (context, index) => const ModelTileSkeleton(),
  );
}
