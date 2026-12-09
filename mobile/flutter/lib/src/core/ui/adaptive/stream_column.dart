import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// The one width rule of a stream read in order (C121): a feed, people,
/// orders, events, results. On a medium or expanded window a stream is ONE
/// column at the web feed's card width, centred in the room it has.
abstract final class StreamLayout {
  /// The widest a stream column grows to: the web feed's 630
  /// (`FeedView.tsx`, max-w-[630px]).
  static const double maxWidth = 630;

  /// The side padding that centres a stream column in a region [region]
  /// wide, never under [margin].
  static double side(double region, {double margin = 0}) =>
      math.max(margin, (region - maxWidth) / 2);
}

/// [child] as a stream column: at most [StreamLayout.maxWidth] wide,
/// centred in the room it has, so a stream is one column at every width.
class StreamColumn extends StatelessWidget {
  const StreamColumn({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => Align(
    alignment: Alignment.topCenter,
    child: ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: StreamLayout.maxWidth),
      child: child,
    ),
  );
}
