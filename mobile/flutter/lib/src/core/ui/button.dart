import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/text_field.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Button` set's `Style` axis (14:88), plus [quietDanger], the
/// row-level destructive rung that Figma leaves silent (Secondary chrome with
/// the danger label).
enum ButtonKind {
  /// Accent fill, on-accent label. One per group.
  primary,

  /// Outline: transparent face, strong hairline, primary-text label.
  secondary,

  /// No chrome, accent-pressed label.
  ghost,

  /// Danger fill, on-accent label.
  destructive,

  /// Secondary chrome, danger label (design-silent in Figma).
  quietDanger,

  /// Glass pill with the on-media label and a rim, over media (Figma On
  /// Media).
  onMedia,

  /// Instagram's grey button: the field grey, no border, primary-text label
  /// (Edit Profile, Share Profile, Following, Message).
  tonal,
}

/// The size axis: [md] is the one standard control height, 48 on every
/// platform; [sm] is a compact 40 size for dense rows.
enum ButtonSize { md, sm }

/// ButtonTouchTarget — a scope in which every [Button] grows its tap area
/// (and slot) to [AppLayoutTokens.touchTarget] while its face keeps the
/// standard height. A floating bar sets it so its buttons are 48 dp targets.
class ButtonTouchTarget extends InheritedWidget {
  const ButtonTouchTarget({required super.child, super.key});

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ButtonTouchTarget>() == null
      ? 0
      : AppLayoutTokens.touchTarget;

  @override
  bool updateShouldNotify(ButtonTouchTarget oldWidget) => false;
}

/// Button — the Figma `Button` set (14:88): Platform (iOS 12 px radius and
/// Button type, Android pill and Body Strong) x Style x State. Hover,
/// pressed, focus and disabled are runtime states; [loading] blocks taps and
/// swaps the label for a spinner, or, with a [loadingLabel], for the Figma
/// Loading drawing (raised fill, that label in secondary text).
class Button extends StatelessWidget {
  const Button({
    required this.label,
    required this.onPressed,
    this.kind = ButtonKind.primary,
    this.size = ButtonSize.md,
    this.loading = false,
    this.loadingLabel,
    this.expand = false,
    this.matchField = false,
    this.icon,
    this.platform,
    this.focusNode,
    super.key,
  });

  final String label;

  /// Tap handler; `null` renders the Disabled state.
  final VoidCallback? onPressed;
  final ButtonKind kind;
  final ButtonSize size;
  final bool loading;

  /// The busy wording ('Sending…'); no spinner is drawn when set.
  final String? loadingLabel;

  /// Stretch to the parent's width.
  final bool expand;

  /// Sits beside or inside a text field: takes the field's height and
  /// radius, on every platform.
  final bool matchField;

  /// Leading 20 px glyph (Figma `showIcon`, Primary, Secondary, Ghost and
  /// Destructive).
  final IconData? icon;

  /// Override the platform drawing; the theme platform when null.
  final AppPlatform? platform;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final resolved = AppPlatform.resolve(context, platform);
    final ios = resolved.isIos;

    final compact = size == ButtonSize.sm;
    final height = matchField
        ? kFieldMinHeight
        : compact
        ? AppIconButton.touchTarget
        : AppLayoutTokens.controlHeight;
    final ghost = kind == ButtonKind.ghost;
    final horizontal = compact
        ? AppSpaceTokens.s12
        : ios
        ? AppSpaceTokens.s20
        : ghost
        ? AppSpaceTokens.s12
        : AppSpaceTokens.s24;
    final radius = BorderRadius.circular(
      ios || matchField ? radii.md : radii.full,
    );

    final Color? fill;
    final Color foreground;
    var bordered = false;
    switch (kind) {
      case ButtonKind.primary:
        fill = colors.accentDefault;
        foreground = colors.textOnAccent;
      case ButtonKind.secondary:
        fill = null;
        foreground = colors.textPrimary;
        bordered = true;
      case ButtonKind.ghost:
        fill = null;
        foreground = colors.accentPressed;
      case ButtonKind.destructive:
        fill = colors.stateDanger;
        foreground = colors.textOnAccent;
      case ButtonKind.quietDanger:
        fill = null;
        foreground = colors.stateDanger;
        bordered = true;
      case ButtonKind.onMedia:
        fill = colors.glassPill;
        foreground = colors.textOnMedia;
      case ButtonKind.tonal:
        fill = theme.brightness == Brightness.dark
            ? colors.bgRaised
            : colors.bgGround;
        foreground = colors.textPrimary;
    }
    final worded = loading && loadingLabel != null;
    final dark = theme.brightness == Brightness.dark;
    final baseLabelStyle = ios && !compact
        ? typography.button
        : typography.bodyStrong;
    final edge = bordered ? 1.0 : 0.0;

    return AppPressable(
      onPressed: loading ? null : onPressed,
      focusNode: focusNode,
      semanticLabel: worded ? loadingLabel : label,
      excludeSemantics: true,
      builder: (context, state) {
        // A disabled accent or danger button in Dark keeps the 40% face and
        // reads its label in the secondary text colour, so it holds 3:1.
        final mutedFace =
            !loading &&
            !state.enabled &&
            dark &&
            (kind == ButtonKind.primary || kind == ButtonKind.destructive);
        final ink = worded || mutedFace ? colors.textSecondary : foreground;
        final labelStyle = baseLabelStyle.copyWith(color: ink);
        final content = loading && !worded
            ? SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: foreground,
                ),
              )
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  if (icon != null) ...<Widget>[
                    Icon(icon, size: AppIconTokens.sm, color: ink),
                    const SizedBox(width: AppSpaceTokens.s8),
                  ],
                  Flexible(
                    child: Text(
                      worded ? loadingLabel! : label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      softWrap: false,
                      style: labelStyle,
                    ),
                  ),
                ],
              );
        final surface = Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Container(
              height: height,
              padding: EdgeInsets.symmetric(horizontal: horizontal),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: worded
                    ? colors.bgRaised
                    : mutedFace
                    ? fill!.withValues(alpha: 0.4)
                    : fill,
                borderRadius: radius,
                border: bordered
                    ? Border.all(color: colors.lineStrong)
                    : kind == ButtonKind.onMedia
                    ? Border.all(color: colors.glassRim)
                    : null,
              ),
              child: content,
            ),
            ...appControlOverlays(
              context,
              state,
              radius: radius,
              layerInset: edge,
              ringInset: edge,
            ),
          ],
        );
        final sized = expand
            ? SizedBox(width: double.infinity, child: surface)
            : surface;
        final face = loading || mutedFace ? sized : appDim(state, sized);
        final target = ButtonTouchTarget.of(context);
        return target > height
            ? ConstrainedBox(
                constraints: BoxConstraints(minHeight: target),
                child: Align(widthFactor: 1, child: face),
              )
            : face;
      },
    );
  }
}
