import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:material_ui/material_ui.dart';

/// A menu of medium and expanded windows (Figma Create Menu): a 320 wide
/// card, every corner 20, centred on the window over a clear scrim, a tap
/// outside closing it. Rows are `MenuItem`s in [child].
Future<T?> showMenuCard<T>(
  BuildContext context, {
  required Widget child,
  double width = 320,
}) => Sheet.showCard<T>(
  context,
  barrierColor: AppFixedColors.clear,
  (context) => MenuCard(width: width, child: child),
);

/// The card of [showMenuCard].
class MenuCard extends StatelessWidget {
  const MenuCard({required this.child, this.width = 320, super.key});

  final Widget child;
  final double width;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radius = BorderRadius.circular(theme.extension<AppRadii>()!.xl);
    return Center(
      child: SizedBox(
        width: width,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: colors.bgSurface,
            borderRadius: radius,
            border: Border.all(color: colors.lineHairline),
            boxShadow: <BoxShadow>[
              BoxShadow(
                color: colors.overlayShadow,
                blurRadius: AppSpaceTokens.s24,
                offset: const Offset(0, AppSpaceTokens.s8),
              ),
            ],
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s4),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}
