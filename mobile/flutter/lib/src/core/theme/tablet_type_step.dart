import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:material_ui/material_ui.dart';

/// Gives everything below it the tablet type step ([AppTypography.tablet],
/// body 17 pt) in a window [AppTypography.tabletMinWidth] wide or more, and
/// the phone scale below that. Placed once, above the router, so no screen
/// sets its own sizes.
class TabletTypeStep extends StatelessWidget {
  const TabletTypeStep({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.sizeOf(context).width < AppTypography.tabletMinWidth) {
      return child;
    }
    return Theme(
      data: AppTheme.themed(Theme.of(context), AppTypography.tablet),
      child: child,
    );
  }
}
