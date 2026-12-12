import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// AppPageLead — the Figma `Page Lead` (734:67266): a 12 px [eyebrow] line
/// and an optional 14 px [subtitle], both secondary text, under the inline
/// header. 20 px sides, 8 px above, 20 px below, with or
/// without the subtitle.
class AppPageLead extends StatelessWidget {
  const AppPageLead({
    this.eyebrow,
    this.subtitle,
    this.subtitleMaxLines,
    super.key,
  }) : assert(eyebrow != null || subtitle != null, 'a lead needs a line');

  final String? eyebrow;
  final String? subtitle;

  /// Lines the subtitle may take before it ends in an ellipsis; all when null.
  final int? subtitleMaxLines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    return ConstrainedBox(
      constraints: const BoxConstraints(),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppLayoutTokens.pageMargin,
          AppSpaceTokens.s8,
          AppLayoutTokens.pageMargin,
          AppLayoutTokens.blockGap,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpaceTokens.s6,
          children: <Widget>[
            if (eyebrow != null)
              SizedBox(
                width: double.infinity,
                child: Text(
                  eyebrow!,
                  style: typography.caption.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
              ),
            if (subtitle != null)
              SizedBox(
                width: double.infinity,
                child: Text(
                  subtitle!,
                  maxLines: subtitleMaxLines,
                  overflow: subtitleMaxLines == null
                      ? TextOverflow.clip
                      : TextOverflow.ellipsis,
                  style: typography.body.copyWith(color: colors.textSecondary),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
