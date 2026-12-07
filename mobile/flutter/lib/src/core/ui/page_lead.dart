import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// AppPageLead — the Figma `Page Lead` (734:67266): a 12 px [eyebrow] line
/// and an optional 14 px [subtitle], both secondary text, under the inline
/// header. 16 px sides, 4 px above, 12 px below, 60 px tall at least, with or
/// without the subtitle.
class AppPageLead extends StatelessWidget {
  const AppPageLead({this.eyebrow, this.subtitle, super.key})
    : assert(eyebrow != null || subtitle != null, 'a lead needs a line');

  final String? eyebrow;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 60),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpaceTokens.s16,
          AppSpaceTokens.s4,
          AppSpaceTokens.s16,
          AppSpaceTokens.s12,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpaceTokens.s4,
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
                  style: typography.body.copyWith(color: colors.textSecondary),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
