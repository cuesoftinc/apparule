import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// AppLookCard — the Figma `Card` set (17:92): a look tile with a 124 px
/// [image], the [title], the [designer] line, the [price] in the Heading
/// style and an optional [badge] (usually a fit badge). It stretches to the
/// width it is given (Figma draws 184). States follow the pointer, press,
/// keyboard focus and a null [onPressed].
class AppLookCard extends StatelessWidget {
  const AppLookCard({
    required this.title,
    required this.designer,
    required this.price,
    required this.onPressed,
    this.image,
    this.badge,
    this.focusNode,
    super.key,
  });

  final String title;
  final String designer;
  final String price;
  final ImageProvider? image;

  /// The fit badge under the price; hidden when null.
  final AppBadge? badge;

  /// Tap handler; `null` renders the Disabled state.
  final VoidCallback? onPressed;
  final FocusNode? focusNode;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final radius = BorderRadius.circular(radii.lg);

    return AppPressable(
      onPressed: onPressed,
      focusNode: focusNode,
      semanticLabel: '$title, $designer, $price',
      excludeSemantics: true,
      builder: (context, state) => appDim(
        state,
        Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: colors.bgSurface,
                borderRadius: radius,
                border: Border.all(color: colors.lineHairline),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  SizedBox(
                    height: 124,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.bgRaised,
                        image: image == null
                            ? null
                            : DecorationImage(image: image!, fit: BoxFit.cover),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(AppSpaceTokens.s12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      spacing: AppSpaceTokens.s4,
                      children: <Widget>[
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: typography.bodyStrong.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                        Text(
                          designer,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: typography.caption.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                        Text(
                          price,
                          maxLines: 1,
                          style: typography.heading.copyWith(
                            color: colors.textPrimary,
                          ),
                        ),
                        ?badge,
                      ],
                    ),
                  ),
                ],
              ),
            ),
            ...appControlOverlays(
              context,
              state,
              radius: radius,
              layerInset: 1,
              ringInset: 1,
            ),
          ],
        ),
      ),
    );
  }
}
