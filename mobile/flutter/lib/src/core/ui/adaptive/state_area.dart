import 'package:material_ui/material_ui.dart';

/// A page's Loading, Empty or Error state on a medium or expanded window
/// (C84): the page's own [header] (its title bar, tabs or filters) runs the
/// full width and the state sits centred in all the room below it, never
/// inside a phone-width column.
class AdaptiveStateArea extends StatelessWidget {
  const AdaptiveStateArea({
    required this.child,
    this.header,
    this.maxWidth = 480,
    super.key,
  });

  /// The state: a StateMessage, a skeleton or a retry block.
  final Widget child;

  /// The page chrome above the state, laid out across the full width.
  final Widget? header;

  /// The widest the state's text runs.
  final double maxWidth;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      ?header,
      Expanded(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: maxWidth),
            child: child,
          ),
        ),
      ),
    ],
  );
}
