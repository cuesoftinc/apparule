import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:material_ui/material_ui.dart';

/// AppRunwayTile — the Figma `Runway Tile` (143:2228): the landing's runway
/// moment, a photo on a surface tile with a hairline edge, a Runway Walk
/// badge and a motion cue (play glyph, progress track, clip length) at the
/// bottom left. It fills the frame it is given; the first onboarding page
/// draws it at 353 x 412. Local part: no shared component covers it.
class AppRunwayTile extends StatelessWidget {
  const AppRunwayTile({
    required this.image,
    required this.badgeLabel,
    required this.duration,
    this.progress = 34 / 56,
    super.key,
  });

  final ImageProvider image;
  final String badgeLabel;

  /// The clip length in the motion cue, for example `0:12`.
  final String duration;

  /// Share of the 56 px track already played (Figma draws 34 of 56).
  final double progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bgSurface,
        borderRadius: BorderRadius.circular(radii.lg),
        border: Border.all(color: colors.lineHairline),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radii.lg - 1),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            Image(image: image, fit: BoxFit.cover, excludeFromSemantics: true),
            Positioned(
              left: 11,
              bottom: 47,
              child: AppBadge(label: badgeLabel),
            ),
            Positioned(
              left: 11,
              bottom: 11,
              child: ExcludeSemantics(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: colors.bgGround,
                    borderRadius: BorderRadius.circular(radii.full),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(
                      AppSpaceTokens.s6,
                      AppSpaceTokens.s6,
                      AppSpaceTokens.s10,
                      AppSpaceTokens.s6,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: AppSpaceTokens.s8,
                      children: <Widget>[
                        Icon(
                          AppIcons.play,
                          size: 16,
                          color: colors.textPrimary,
                        ),
                        SizedBox(
                          width: 56,
                          height: 4,
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(radii.full),
                            child: Stack(
                              children: <Widget>[
                                Positioned.fill(
                                  child: ColoredBox(color: colors.lineHairline),
                                ),
                                Positioned(
                                  left: 0,
                                  top: 0,
                                  bottom: 0,
                                  width: 56 * progress,
                                  child: ColoredBox(
                                    color: colors.accentDefault,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        Text(
                          duration,
                          style: typography.label.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
