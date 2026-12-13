import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_surface.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_image.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// OrderCard — the Figma `Order Card` (531:4219): the look, the title, who it
/// is with, the price (through `formatMoney`, passed in) and the status
/// [badge] the caller draws. One card for the phone Orders list and the iPad
/// panes, 16 padded with no edge line as the master draws it: [selected] is
/// the order open beside its list and [action] a contextual button 12 under
/// the row. Cards stand [gap] apart. The price is never cut: the badge drops
/// under it when the two do not fit.
class OrderCard extends StatelessWidget {
  const OrderCard({
    required this.title,
    required this.subtitle,
    required this.price,
    required this.badge,
    this.image,
    this.onPressed,
    this.semanticLabel,
    this.selected = false,
    this.action,
    this.titleLines = 1,
    super.key,
  });

  final String title;
  final String subtitle;
  final String price;
  final Widget badge;

  /// The look's picture; null draws the garment mark on the raised ground.
  final ImageProvider<Object>? image;
  final VoidCallback? onPressed;
  final String? semanticLabel;
  final bool selected;
  final Widget? action;
  final int titleLines;

  /// The space between two cards in a list: the master's 8 above and below.
  static const double gap = AppSpaceTokens.s16;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return AppSurface(
      onPressed: onPressed,
      semanticLabel: semanticLabel ?? title,
      selected: selected,
      edge: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppLayoutTokens.itemGap,
            children: <Widget>[
              ClipRRect(
                borderRadius: BorderRadius.circular(context.appRadii.md),
                child: SizedBox.square(
                  dimension: 64,
                  child: ColoredBox(
                    color: colors.bgRaised,
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        Center(
                          child: Icon(
                            AppIcons.shirt,
                            size: 22,
                            color: colors.textSecondary,
                          ),
                        ),
                        if (image != null) SkeletonImage(image: image!),
                      ],
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpaceTokens.s2,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: titleLines,
                      overflow: TextOverflow.ellipsis,
                      style: type.bodyStrong.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.caption.copyWith(color: colors.textSecondary),
                    ),
                    SizedBox(
                      width: double.infinity,
                      child: Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: AppSpaceTokens.s8,
                        runSpacing: AppSpaceTokens.s4,
                        children: <Widget>[
                          Text(
                            price,
                            maxLines: 1,
                            style: type.price.copyWith(
                              color: colors.textPrimary,
                              fontFeatures: const <FontFeature>[
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          badge,
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          ?action,
        ],
      ),
    );
  }
}

/// OrderCardSkeleton — an [OrderCard] before it loads: the same card, 64
/// thumbnail, three lines and the status pill, and (with [action]) the
/// button under them.
class OrderCardSkeleton extends StatelessWidget {
  const OrderCardSkeleton({this.action = false, super.key});

  final bool action;

  @override
  Widget build(BuildContext context) {
    final radii = context.appRadii;
    return ExcludeSemantics(
      child: AppSurface(
        edge: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppLayoutTokens.itemGap,
              children: <Widget>[
                Skeleton.block(width: 64, height: 64, radius: radii.md),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    spacing: AppSpaceTokens.s8,
                    children: <Widget>[
                      Skeleton.block(width: 180, height: 14),
                      Skeleton.block(width: 120, height: 12),
                      Skeleton.block(width: 80, height: 14),
                    ],
                  ),
                ),
                Skeleton.block(width: 64, height: 24, radius: radii.pill),
              ],
            ),
            if (action)
              Skeleton.block(
                width: double.infinity,
                height: 48,
                radius: radii.pill,
              ),
          ],
        ),
      ),
    );
  }
}
