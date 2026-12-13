import 'package:material_ui/material_ui.dart';

/// Keeps a row's trailing control (a status pill, a Follow button) within
/// [fraction] of the screen width: at larger text sizes it scales down to the
/// cap instead of pushing the row's text out of its box.
class AppTrailingCap extends StatelessWidget {
  const AppTrailingCap({required this.child, this.fraction = 0.4, super.key});

  final Widget child;
  final double fraction;

  @override
  Widget build(BuildContext context) {
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: MediaQuery.sizeOf(context).width * fraction,
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: AlignmentDirectional.centerEnd,
        child: child,
      ),
    );
  }
}
