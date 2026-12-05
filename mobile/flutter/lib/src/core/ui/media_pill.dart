import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// AppMediaPill — the Figma `Media Pill` (544:4440): a dark glass pill on a
/// photo, a 14 px [icon] and a 12 px label in text/on-media over media/pill
/// with a media/rim edge. The two fills are the same in Light and Dark.
class AppMediaPill extends StatelessWidget {
  const AppMediaPill({required this.label, this.icon, super.key});

  final String label;
  final IconData? icon;

  /// Figma variable media/pill, rgba(14, 18, 32, 0.65).
  static const Color fill = Color(0xA60E1220);

  /// Figma variable media/rim, rgba(255, 255, 255, 0.2).
  static const Color rim = Color(0x33FFFFFF);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;

    return DecoratedBox(
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(radii.full),
        border: Border.all(color: rim),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          AppSpaceTokens.s10,
          AppSpaceTokens.s6,
          AppSpaceTokens.s12,
          AppSpaceTokens.s6,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpaceTokens.s6,
          children: <Widget>[
            if (icon != null) Icon(icon, size: 14, color: colors.textOnMedia),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: typography.label.copyWith(color: colors.textOnMedia),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
