import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Fit Read-out` fit axis.
enum AppFit { fits, tight }

/// AppFitReadout — the Figma `Fit Read-out` set (16:110): how a look fits
/// the vault measurements. A status dot, a coloured [title] and a [detail]
/// caption on a hairline surface card. It is also the Fit Badge on the feed,
/// the Welcome hero read-out and the callouts on the try-on stage. [wrap]
/// is the measurements Confidence block: it fills the width and the detail
/// wraps instead of ending in an ellipsis.
class AppFitReadout extends StatelessWidget {
  const AppFitReadout({
    required this.title,
    required this.detail,
    this.fit = AppFit.fits,
    this.wrap = false,
    super.key,
  });

  final String title;
  final String detail;
  final AppFit fit;
  final bool wrap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final tight = fit == AppFit.tight;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bgSurface,
        border: Border.all(color: colors.lineHairline),
        borderRadius: BorderRadius.circular(radii.lg),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
          AppSpaceTokens.s10,
          AppSpaceTokens.s10,
          AppSpaceTokens.s12,
          AppSpaceTokens.s10,
        ),
        child: Row(
          mainAxisSize: wrap ? MainAxisSize.max : MainAxisSize.min,
          children: <Widget>[
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: tight ? colors.stateTightTint : colors.stateFitsTint,
                borderRadius: BorderRadius.circular(radii.full),
              ),
              child: Icon(
                tight ? AppIcons.alertCircle : AppIcons.check,
                size: AppIconTokens.small,
                color: tight ? colors.stateTight : colors.stateFits,
              ),
            ),
            const SizedBox(width: AppSpaceTokens.s10),
            Flexible(
              fit: wrap ? FlexFit.tight : FlexFit.loose,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: typography.bodyStrong.copyWith(
                      color: tight ? colors.stateTight : colors.stateFits,
                    ),
                  ),
                  if (detail.isNotEmpty) ...<Widget>[
                    const SizedBox(height: AppSpaceTokens.s2),
                    Text(
                      detail,
                      maxLines: wrap ? null : 1,
                      overflow: wrap ? null : TextOverflow.ellipsis,
                      style: typography.caption.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// AppFitReadoutSkeleton — [AppFitReadout]'s loading layout (the
/// wrapping block): the same hairline card on the same padding with its 28
/// px status disc and its title and detail lines.
class AppFitReadoutSkeleton extends StatelessWidget {
  const AppFitReadoutSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bgSurface,
        border: Border.all(color: colors.lineHairline),
        borderRadius: BorderRadius.circular(radii.lg),
      ),
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
          AppSpaceTokens.s10,
          AppSpaceTokens.s10,
          AppSpaceTokens.s12,
          AppSpaceTokens.s10,
        ),
        child: Row(
          children: <Widget>[
            const Skeleton.block(width: 28, height: 28, round: true),
            const SizedBox(width: AppSpaceTokens.s10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SkeletonText(style: typography.bodyStrong, width: 140),
                  const SizedBox(height: AppSpaceTokens.s2),
                  SkeletonText(style: typography.caption, lines: 2),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
