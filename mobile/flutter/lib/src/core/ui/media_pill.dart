import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:flutter/rendering.dart';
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
    final tappable = onPressed == null
        ? content
        : AppTapArea(
            onPressed: onPressed,
            semanticLabel: semanticLabel ?? label,
            radius: BorderRadius.circular(radii.full),
            layerInset: AppSpaceTokens.s6,
            ringInset: AppSpaceTokens.s6,
            builder: (context, state) => content,
          );
    // With a trailing part the pill's own vertical padding moves inside, so
    // the trailing part gets the whole 28 px for its hit area.
    final hasTrailing = trailing != null;
    final leading = hasTrailing
        ? Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s6),
            child: tappable,
          )
        : tappable;

    final pill = Container(
      padding: EdgeInsetsDirectional.fromSTEB(
        AppSpaceTokens.s10,
        hasTrailing ? 0 : AppSpaceTokens.s6,
        AppSpaceTokens.s12,
        hasTrailing ? 0 : AppSpaceTokens.s6,
      ),
      decoration: BoxDecoration(
        color: fill,
        borderRadius: BorderRadius.circular(radii.full),
        border: Border.all(color: rim),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          Flexible(child: leading),
          if (hasTrailing) SizedBox(height: 28, child: trailing),
        ],
      ),
    );
    return onPressed == null ? pill : _HitExpand(child: pill);
  }
}

/// Lets a tap just above or below its child, up to a 44 pt target, land on
/// whatever the child has at that x on its middle line. Layout and paint are
/// untouched, so the highlight stays at the pill's own size.
class _HitExpand extends SingleChildRenderObjectWidget {
  const _HitExpand({required super.child});

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderHitExpand();
}

class _RenderHitExpand extends RenderProxyBox {
  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    final reach = (AppIconButton.touchTarget - size.height) / 2;
    final nearEdge =
        position.dx >= 0 &&
        position.dx <= size.width &&
        position.dy >= -reach &&
        position.dy <= size.height + reach;
    if (!nearEdge) return false;
    final inside = position.dy >= 0 && position.dy <= size.height;
    return super.hitTest(
      result,
      position: inside ? position : Offset(position.dx, size.height / 2),
    );
  }
}
