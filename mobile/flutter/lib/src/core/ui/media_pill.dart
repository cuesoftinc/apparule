import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// AppMediaPill — the Figma `Media Pill` (544:4440): a dark glass pill on a
/// photo, a 14 px [icon] and a 12 px label in text/on-media over media/pill
/// with a media/rim edge. The two fills are the same in Light and Dark.
///
/// With [onPressed] the glyph and label are a button (pointer cursor, hover,
/// pressed and focus ring, named [semanticLabel]); [trailing] is whatever
/// sits after them in the pill, such as a clip's track and clock.
class AppMediaPill extends StatelessWidget {
  const AppMediaPill({
    required this.label,
    this.icon,
    this.onPressed,
    this.semanticLabel,
    this.trailing,
    super.key,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final String? semanticLabel;
  final Widget? trailing;

  /// Figma variable media/pill, rgba(14, 18, 32, 0.65).
  static const Color fill = AppFixedColors.mediaPillFill;

  /// Figma variable media/rim, rgba(255, 255, 255, 0.2).
  static const Color rim = AppFixedColors.mediaPillRim;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;

    final content = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpaceTokens.s6,
      children: <Widget>[
        if (icon != null)
          Icon(icon, size: AppIconTokens.tiny, color: colors.textOnMedia),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: typography.label.copyWith(color: colors.textOnMedia),
          ),
        ),
      ],
    );
    final pressable = onPressed != null;
    final tappable = !pressable
        ? content
        : AppTapArea(
            onPressed: onPressed,
            semanticLabel: semanticLabel ?? label,
            radius: BorderRadius.circular(radii.full),
            builder: (context, state) => SizedBox(
              height: AppIconButton.touchTarget,
              child: Center(child: content),
            ),
          );
    final hasTrailing = trailing != null;
    const start = AppSpaceTokens.s10;
    const end = AppSpaceTokens.s12;
    final row = Padding(
      padding: EdgeInsetsDirectional.fromSTEB(
        start,
        hasTrailing || pressable ? 0 : AppSpaceTokens.s6,
        end,
        hasTrailing || pressable ? 0 : AppSpaceTokens.s6,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          Flexible(child: tappable),
          if (hasTrailing) SizedBox(height: 28, child: trailing),
        ],
      ),
    );
    final decoration = BoxDecoration(
      color: fill,
      borderRadius: BorderRadius.circular(radii.full),
      border: Border.all(color: rim),
    );
    // The pill stays 28 high; a tappable one is a 44 slot with the pill
    // painted behind its middle, so the hit area is the touch target.
    if (!pressable) return DecoratedBox(decoration: decoration, child: row);
    const inset = (AppIconButton.touchTarget - 28) / 2;
    return Stack(
      children: <Widget>[
        Positioned.fill(
          top: inset,
          bottom: inset,
          child: DecoratedBox(decoration: decoration),
        ),
        row,
      ],
    );
  }
}
