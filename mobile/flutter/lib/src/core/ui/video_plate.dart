import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/photo_slot.dart';
import 'package:material_ui/material_ui.dart';

/// AppVideoPlate — the Figma `Art · Video Plate` (29:666): a full-bleed look
/// video poster with a [fitReadout] top left, the [actionRail] on the right,
/// a surface caption panel carrying the designer, [caption], [price] and a
/// "Made to Measure" badge, and a 3 px progress track on the bottom edge.
class AppVideoPlate extends StatelessWidget {
  const AppVideoPlate({
    required this.designer,
    required this.city,
    required this.caption,
    required this.price,
    required this.madeLabel,
    this.progress = 0,
    this.image,
    this.fitReadout,
    this.actionRail,
    this.semanticLabel,
    super.key,
  }) : assert(progress >= 0 && progress <= 1, 'progress is 0 to 1');

  /// The caption panel height.
  static const double panelHeight = 138;

  final String designer;
  final String city;
  final String caption;
  final String price;

  /// The badge beside the price ("Made to Measure").
  final String madeLabel;

  /// Playback position, 0 to 1.
  final double progress;
  final ImageProvider? image;

  /// Usually an `AppFitReadout`.
  final Widget? fitReadout;

  /// Usually an `AppActionRail`.
  final Widget? actionRail;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    // The plate's text sits on fixed-height media: a larger text size drops
    // the caption to one line instead of overflowing the plate.
    final enlarged = MediaQuery.textScalerOf(context).scale(1) > 1;

    return ColoredBox(
      color: colors.bgRaised,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          AppPhotoSlot(
            image: image,
            width: double.infinity,
            height: null,
            radius: 0,
            semanticLabel: semanticLabel,
          ),
          if (fitReadout != null)
            Positioned(left: AppSpaceTokens.s16, top: 6, child: fitReadout!),
          if (actionRail != null)
            Positioned(
              right: AppSpaceTokens.s16,
              bottom: panelHeight + AppSpaceTokens.s16,
              child: actionRail!,
            ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: panelHeight,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.bgSurface,
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(radii.xl),
                ),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s16,
                  0,
                ),
                child: Align(
                  alignment: Alignment.topLeft,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 276),
                    child: MediaQuery.withClampedTextScaling(
                      maxScaleFactor: 1.3,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: AppSpaceTokens.s8,
                        children: <Widget>[
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            spacing: AppSpaceTokens.s8,
                            children: <Widget>[
                              Flexible(
                                child: Text(
                                  designer,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: typography.bodyStrong.copyWith(
                                    color: colors.textPrimary,
                                  ),
                                ),
                              ),
                              Text(
                                city,
                                maxLines: 1,
                                style: typography.caption.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                          Text(
                            caption,
                            maxLines: enlarged ? 1 : 2,
                            overflow: TextOverflow.ellipsis,
                            style: typography.body.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                          Row(
                            spacing: AppSpaceTokens.s10,
                            children: <Widget>[
                              Text(
                                price,
                                maxLines: 1,
                                style: typography.heading.copyWith(
                                  color: colors.textPrimary,
                                ),
                              ),
                              Flexible(child: AppBadge(label: madeLabel)),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            height: 3,
            child: Stack(
              children: <Widget>[
                DecoratedBox(
                  decoration: BoxDecoration(color: colors.lineHairline),
                  child: const SizedBox.expand(),
                ),
                FractionallySizedBox(
                  widthFactor: progress,
                  child: DecoratedBox(
                    decoration: BoxDecoration(color: colors.accentDefault),
                    child: const SizedBox.expand(),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
