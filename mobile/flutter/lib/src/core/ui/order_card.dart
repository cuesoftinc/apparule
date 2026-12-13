import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_surface.dart';
import 'package:apparule/src/core/ui/skeleton_image.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// OrderCard — the Figma `Order Card` (531:4219): the look, the title, who it
/// is with, the price (through `formatMoney`, passed in) and the status
/// [badge] the caller draws. One card for the phone Orders list and the iPad
/// panes: [edge] false is the white pane card, [selected] the order open
/// beside its list, and [action] a contextual button under the row. The
/// price is never cut: the badge drops under it when the two do not fit.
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
    this.edge = true,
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
  final bool edge;
  final Widget? action;
  final int titleLines;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return AppSurface(
      padding: const EdgeInsets.all(AppLayoutTokens.cardPadding),
      onPressed: onPressed,
      semanticLabel: semanticLabel ?? title,
      selected: selected,
      edge: edge,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: AppSpaceTokens.s16,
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
                    const SizedBox(height: AppSpaceTokens.s2),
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
