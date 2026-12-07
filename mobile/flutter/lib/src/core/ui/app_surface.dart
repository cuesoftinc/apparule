import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// AppSurface — the Figma card surface the frames use for grouped content
/// (the Delete Account list, the Look Card): the surface fill, a hairline
/// border and the large radius. With [onPressed] it is a tappable row that
/// takes the pointer cursor, hover, pressed and focus states.
class AppSurface extends StatelessWidget {
  const AppSurface({
    required this.child,
    this.padding = const EdgeInsets.all(AppSpaceTokens.s16),
    this.onPressed,
    this.semanticLabel,
    this.focusNode,
    super.key,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  /// Makes the surface tappable.
  final VoidCallback? onPressed;
  final String? semanticLabel;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radius = BorderRadius.circular(theme.extension<AppRadii>()!.lg);

    Widget surface() => DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bgSurface,
        borderRadius: radius,
        border: Border.all(color: colors.lineHairline),
      ),
      child: Padding(padding: padding, child: child),
    );

    if (onPressed == null) return surface();

    return AppPressable(
      onPressed: onPressed,
      focusNode: focusNode,
      semanticLabel: semanticLabel,
      builder: (context, state) => Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          surface(),
          ...appControlOverlays(
            context,
            state,
            radius: radius,
            layerInset: 1,
            ringInset: 1,
          ),
        ],
      ),
    );
  }
}

/// AppSectionLabel — the Body Strong label above a group, as in the Figma
/// `List Label` ("What Gets Deleted").
class AppSectionLabel extends StatelessWidget {
  const AppSectionLabel(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    return Semantics(
      header: true,
      child: Text(
        text,
        style: typography.bodyStrong.copyWith(color: colors.textPrimary),
      ),
    );
  }
}
