import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:material_ui/material_ui.dart';

/// AppInfoRow — the Figma `Info Row` (63:793): a 36 px accent-tint circle
/// holding an [icon], a [title] and a secondary [detail].
class AppInfoRow extends StatelessWidget {
  const AppInfoRow({
    required this.icon,
    required this.title,
    this.detail,
    super.key,
  });

  final IconData icon;
  final String title;

  /// The secondary line; hidden when null.
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 38),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: colors.accentTint,
              borderRadius: BorderRadius.circular(radii.full),
            ),
            child: Icon(
              icon,
              size: AppIconTokens.md,
              color: colors.accentPressed,
            ),
          ),
          const SizedBox(width: AppSpaceTokens.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              spacing: AppSpaceTokens.s2,
              children: <Widget>[
                Text(
                  title,
                  style: typography.bodyStrong.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
                if (detail != null)
                  Text(
                    detail!,
                    style: typography.caption.copyWith(
                      color: colors.textSecondary,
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

/// The loading drawing of an [AppInfoRow]: the 36 disc, the title line over
/// [detailLines] lines of detail.
class AppInfoRowSkeleton extends StatelessWidget {
  const AppInfoRowSkeleton({this.detailLines = 2, super.key});

  final int detailLines;

  @override
  Widget build(BuildContext context) {
    final typography = Theme.of(context).extension<AppTypography>()!;
    return ExcludeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 38),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            const Skeleton.block(width: 36, height: 36, round: true),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpaceTokens.s2,
                children: <Widget>[
                  SkeletonTextLine(style: typography.bodyStrong, width: 160),
                  for (var i = 0; i < detailLines; i++)
                    SkeletonTextLine(
                      style: typography.caption,
                      width: i == detailLines - 1 ? 200 : null,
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
