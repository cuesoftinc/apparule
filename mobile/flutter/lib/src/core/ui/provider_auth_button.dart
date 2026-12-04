import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// ProviderAuthButton — the sign-in provider CTA behind `GoogleAuthButton`
/// and `AppleAuthButton`, the Figma set 83:887; web siblings
/// `GoogleAuthButton.tsx` and `AppleAuthButton.tsx` (design.md §8.2b
/// contract): brand mark + label · state default / pressed / loading /
/// disabled ·
/// token-true through the theme extensions. 48px tall, card radius,
/// hairline border, elevated surface; loading keeps the mark and swaps the
/// label for a spinner; pressed tints the surface (the web sibling's 18%
/// gray active recipe); disabled dims to 40%. A provider whose brand rules fix
/// the colours (Apple) passes [backgroundColor], [foregroundColor] and
/// [borderColor]; the rest follow the theme.
class ProviderAuthButton extends StatelessWidget {
  const ProviderAuthButton({
    required this.label,
    required this.markAsset,
    required this.onPressed,
    this.tintMark = false,
    this.loading = false,
    this.backgroundColor,
    this.foregroundColor,
    this.borderColor,
    super.key,
  });

  final String label;

  /// Fixed brand colours; the theme's when null.
  final Color? backgroundColor;
  final Color? foregroundColor;
  final Color? borderColor;

  /// The brand mark's SVG asset.
  final String markAsset;

  /// Paints the mark in the text colour so a one-colour mark follows the
  /// theme; a multi-colour mark keeps its own colours.
  final bool tintMark;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final spacing = theme.extension<AppSpacing>()!;
    final typography = theme.extension<AppTypography>()!;
    final foreground = foregroundColor ?? colors.text;
    return OutlinedButton(
      onPressed: loading ? null : onPressed,
      style:
          OutlinedButton.styleFrom(
            minimumSize: const Size.fromHeight(48),
            padding: EdgeInsets.symmetric(horizontal: spacing.s6),
            backgroundColor: backgroundColor ?? colors.bgElev,
            foregroundColor: foreground,
            disabledForegroundColor: foreground.withValues(alpha: 0.4),
            side: BorderSide(color: borderColor ?? colors.border),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(radii.card),
            ),
            textStyle: typography.body16SemiBold,
          ).copyWith(
            // Pressed state (Figma 83:887): the web sibling's
            // rgba(128,128,128,0.18) surface tint.
            overlayColor: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.pressed)
                  ? const Color(0xFF808080).withValues(alpha: 0.18)
                  : null,
            ),
          ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          SvgPicture.asset(
            markAsset,
            width: 18,
            height: 18,
            colorFilter: tintMark
                ? ColorFilter.mode(foreground, BlendMode.srcIn)
                : null,
          ),
          SizedBox(width: spacing.s3),
          if (loading)
            SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: foregroundColor ?? colors.text2,
              ),
            )
          else
            // Flexible + ellipsis: the label clamps instead of
            // overflowing the row on narrow (~390px) viewports — the
            // boot-surface overflow the C6 lane flagged (C1 renders
            // for a frame while the session restore resolves).
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
      ),
    );
  }
}

/// "Continue with Apple" — shown on iOS and web. Apple's Human Interface
/// Guidelines for a custom Sign in with Apple button: an approved title, the
/// Apple logo before it, a white fill with black logo and title in both themes
/// (the white style, outlined in black), side margins far over the minimum.
class AppleAuthButton extends StatelessWidget {
  const AppleAuthButton({
    required this.label,
    required this.onPressed,
    this.loading = false,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) => ProviderAuthButton(
    label: label,
    markAsset: 'assets/images/apple_mark.svg',
    tintMark: true,
    backgroundColor: const Color(0xFFFFFFFF),
    foregroundColor: const Color(0xFF000000),
    borderColor: const Color(0xFF000000),
    loading: loading,
    onPressed: onPressed,
  );
}
