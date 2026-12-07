import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// CaughtUpDivider — the Figma `CaughtUpDivider` set (96:1214, single
/// component); web sibling `CaughtUpDivider.tsx`. MI-6: "You're all
/// caught up ✓" — accent check glyph between a hairline pair, shown after
/// 48h-old content (C2-caught-up, C10).
class CaughtUpDivider extends StatelessWidget {
  const CaughtUpDivider({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final hairline = Expanded(
      child: Container(height: 1, color: colors.lineHairline),
    );

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s24),
      child: Row(
        children: <Widget>[
          hairline,
          Flexible(
            flex: 6,
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpaceTokens.s16,
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: AppSpaceTokens.s8,
                children: <Widget>[
                  Icon(
                    LucideIcons.circleCheck,
                    size: 20,
                    color: colors.accentDefault,
                  ),
                  Flexible(
                    child: Text(
                      'You’re all caught up',
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: typography.bodyStrong.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          hairline,
        ],
      ),
    );
  }
}
