import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// The pill heights the masters draw, rim included: 26 for the Duration and
/// Sponsored chips, 30 for the Media Pill, 32 for the Look Tag Chip. The
/// rimless tones stand 24 (live, count) and 32 (the accent pill).
enum AppPillSize {
  sm(4, AppSpaceTokens.s10, 4, AppSpaceTokens.s8, AppSpaceTokens.s4),
  md(6, AppSpaceTokens.s10, 6, AppSpaceTokens.s10, AppSpaceTokens.s6),
  lg(7, AppSpaceTokens.s12, 8, AppSpaceTokens.s12, AppSpaceTokens.s8);

  const AppPillSize(
    this.vertical,
    this.start,
    this.rimlessVertical,
    this.rimlessStart,
    this.gap,
  );

  /// The vertical and leading padding with the rim.
  final double vertical;
  final double start;

  /// The same on a tone without a rim.
  final double rimlessVertical;
  final double rimlessStart;

  /// The space between the glyph and the label.
  final double gap;
}

/// The pill's fill: the dark media glass with its rim, the red on-air pill,
/// the solid overlay scrim of the Viewer Count Chip and the Replay badge, or
/// the accent pill of a choice made on a photo (the story audience). The
/// last three have no rim.
enum AppPillTone { media, live, scrim, accent }

/// AppMediaPill — the Figma `Media Pill` (544:4440): a dark glass pill on a
/// photo, a 14 px [icon] and a 12 px label in text/on-media over media/pill
/// with a media/rim edge. The two fills are the same in Light and Dark.
///
/// With [onPressed] the glyph and label are a button (pointer cursor, hover,
/// pressed and focus ring, named [semanticLabel]); [trailing] is whatever
/// sits after them in the pill, such as a clip's track and clock. [size] and
/// [tone] cover the duration, count, Sponsored, Live, Replay and Try On
/// pills.
class AppMediaPill extends StatelessWidget {
  const AppMediaPill({
    required this.label,
    this.icon,
    this.onPressed,
    this.semanticLabel,
    this.trailing,
    this.trailingIcon,
    this.size = AppPillSize.md,
    this.tone = AppPillTone.media,
    this.dot = false,
    super.key,
  });

  final String label;
  final IconData? icon;
  final VoidCallback? onPressed;
  final String? semanticLabel;
  final Widget? trailing;

  /// A glyph after the label (a chevron).
  final IconData? trailingIcon;
  final AppPillSize size;
  final AppPillTone tone;

  /// A 6 px dot before the label in place of [icon] (the on-air mark).
  final bool dot;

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

    final ink = tone == AppPillTone.accent
        ? colors.textOnAccent
        : colors.textOnMedia;
    final content = Row(
      mainAxisSize: MainAxisSize.min,
      spacing: size.gap,
      children: <Widget>[
        if (dot)
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(
              color: ink,
              shape: BoxShape.circle,
            ),
          )
        else if (icon != null)
          Icon(icon, size: AppIconTokens.tiny, color: ink),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: typography.label.copyWith(color: ink),
          ),
        ),
        if (trailingIcon != null)
          Icon(
            trailingIcon,
            size: AppIconTokens.tiny,
            color: ink,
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

    final rimmed = tone == AppPillTone.media;
    final start = rimmed ? size.start : size.rimlessStart;
    final vertical = rimmed ? size.vertical : size.rimlessVertical;
    final pill = Container(
      padding: EdgeInsetsDirectional.fromSTEB(
        start,
        hasTrailing ? 0 : vertical,
        size == AppPillSize.md && rimmed ? AppSpaceTokens.s12 : start,
        hasTrailing ? 0 : vertical,
      ),
      decoration: BoxDecoration(
        color: switch (tone) {
          AppPillTone.media => fill,
          AppPillTone.live => colors.stateLiveBadge,
          AppPillTone.scrim => colors.overlayScrim,
          AppPillTone.accent => colors.accentDefault,
        },
        borderRadius: BorderRadius.circular(radii.full),
        border: rimmed ? Border.all(color: rim) : null,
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
