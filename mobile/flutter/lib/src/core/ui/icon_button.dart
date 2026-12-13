import 'dart:math' as math;

import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// The Icon Button size axis: Dot 20 (a remove mark on a tile), XS 36 (over
/// media), S 40 (dense rows), M 44, L 48 (the touch target), each with a
/// larger glyph. The face is that size; the tap area is
/// never under [AppIconButton.touchTarget].
enum AppIconButtonSize {
  dot(20, AppIconTokens.micro),
  xs(36, AppIconTokens.sm),
  s(40, AppIconTokens.sm),
  m(44, AppIconTokens.md),
  l(48, AppIconTokens.md);

  const AppIconButtonSize(this.box, this.glyph);

  /// Square edge in logical pixels.
  final double box;

  /// Glyph size in logical pixels.
  final double glyph;
}

/// The Figma `Icon Button` Style axis (14:143).
enum AppIconButtonStyle {
  /// Surface fill with a strong hairline.
  filled,

  /// No fill or border, the header glyph.
  bare,

  /// Glass pill with a rim and an on-media glyph.
  glass,

  /// A raised disc, no border, 8 smaller than the slot: the round button that
  /// sits in a row of segmented segments (Reset View).
  tonal,

  /// The same glass pill with no rim (a flip, sound or remove control over
  /// a photo or the camera).
  media,
}

/// AppIconButton — the Figma `Icon Button` set (14:143): a round control with
/// a surface fill and a strong hairline. [plain] drops the fill and border
/// (the Android header back button); [selected] is the accent-tint fill with
/// an accent border (Action Rail Liked and Saved).
class AppIconButton extends StatelessWidget {
  const AppIconButton({
    required this.icon,
    required this.onPressed,
    required this.semanticLabel,
    this.size = AppIconButtonSize.m,
    this.plain = false,
    this.style = AppIconButtonStyle.filled,
    this.selected = false,
    this.iconColor,
    this.focusNode,
    this.unreadDot = false,
    this.glyphSize,
    this.alignment = Alignment.center,
    super.key,
  });

  /// The least tap area of any icon button, its slot in a row.
  static const double touchTarget = 44;

  final IconData icon;

  /// Tap handler; `null` renders the Disabled state.
  final VoidCallback? onPressed;
  final String semanticLabel;
  final AppIconButtonSize size;
  final bool plain;

  /// Filled, Bare or Glass; [plain] is Bare.
  final AppIconButtonStyle style;
  final bool selected;

  /// Glyph colour override (on-media rails); text primary when null.
  final Color? iconColor;
  final FocusNode? focusNode;

  /// A 12 px accent dot on the glyph's top right (the Home bell's unread
  /// mark).
  final bool unreadDot;

  /// A glyph size other than the size axis's own.
  final double? glyphSize;

  /// Where the face sits inside its tap slot.
  final AlignmentGeometry alignment;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    final radii = Theme.of(context).extension<AppRadii>()!;
    final radius = BorderRadius.circular(radii.full);
    final bare = plain || style == AppIconButtonStyle.bare;
    final media = style == AppIconButtonStyle.media;
    final glass = style == AppIconButtonStyle.glass || media;
    final tonal = style == AppIconButtonStyle.tonal;
    final face = tonal ? size.box - 8 : size.box;
    final glyphColor =
        iconColor ??
        (glass
            ? colors.textOnMedia
            : selected
            ? colors.accentDefault
            : colors.textPrimary);

    return AppPressable(
      onPressed: onPressed,
      focusNode: focusNode,
      semanticLabel: semanticLabel,
      selected: selected ? true : null,
      excludeSemantics: true,
      builder: (context, state) {
        final fill = bare
            ? null
            : glass
            ? colors.glassPill
            : tonal
            ? colors.bgRaised
            : selected
            ? colors.accentTint
            : colors.bgSurface;
        final border = bare || tonal || media
            ? null
            : Border.all(
                color: glass
                    ? colors.glassRim
                    : selected
                    ? colors.accentDefault
                    : colors.lineStrong,
              );
        final slot = math.max(size.box, touchTarget);
        return SizedBox.square(
          dimension: slot,
          child: Align(
            alignment: alignment,
            child: appDim(
              state,
              SizedBox.square(
                dimension: face,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: fill,
                        border: border,
                        borderRadius: radius,
                      ),
                      child: Center(
                        child: Icon(
                          icon,
                          size: glyphSize ?? size.glyph,
                          color: glyphColor,
                        ),
                      ),
                    ),
                    ...appControlOverlays(
                      context,
                      state,
                      radius: radius,
                      layerInset: bare || media ? 0 : 1,
                      ringInset: bare || media ? 0 : 1,
                    ),
                    if (unreadDot)
                      PositionedDirectional(
                        start: size.box / 2 + 6,
                        top: size.box / 2 - 13,
                        child: ExcludeSemantics(
                          child: Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              color: colors.accentDefault,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: colors.bgSurface,
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
