import 'package:flutter_test/flutter_test.dart';

/// Drags [finder] up by [dy] (down when negative) at [speed] dp per second,
/// in 2 dp moves that carry real pointer timestamps, so a scroller sees a
/// finger and not a fling. Lifts the finger at the end.
Future<void> slowDrag(
  WidgetTester tester,
  Finder finder,
  double dy, {
  double speed = 100,
  bool lift = true,
}) async {
  final gesture = await tester.startGesture(tester.getCenter(finder));
  var now = Duration.zero;
  final steps = (dy.abs() / 2).ceil();
  final step = dy.isNegative ? 2.0 : -2.0;
  for (var i = 0; i < steps; i++) {
    now += Duration(microseconds: (2 / speed * 1e6).round());
    await gesture.moveBy(Offset(0, step), timeStamp: now);
    await tester.pump(const Duration(milliseconds: 1));
  }
  if (lift) await gesture.up();
  await tester.pump();
}
