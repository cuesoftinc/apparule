import 'package:apparule/src/core/ui/adaptive/stream_column.dart';
import 'package:material_ui/material_ui.dart';

/// A [StreamColumn] on a [ground] that runs to both sides of it.
class GroundedStream extends StatelessWidget {
  const GroundedStream({required this.child, required this.ground, super.key});

  final Widget child;
  final Color ground;

  @override
  Widget build(BuildContext context) => ColoredBox(
    color: ground,
    child: StreamColumn(child: child),
  );
}
