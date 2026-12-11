import 'package:apparule/src/core/ui/bar_scroll.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

ScrollUpdateNotification _update(
  BuildContext context, {
  required double pixels,
  required double delta,
}) => ScrollUpdateNotification(
  metrics: FixedScrollMetrics(
    minScrollExtent: 0,
    maxScrollExtent: 5000,
    pixels: pixels,
    viewportDimension: 800,
    axisDirection: AxisDirection.down,
    devicePixelRatio: 1,
  ),
  context: context,
  scrollDelta: delta,
);

Future<(BarScrollController, BuildContext)> _setUp(
  WidgetTester tester,
) async {
  await tester.pumpWidget(const SizedBox());
  final controller = BarScrollController(vsync: const TestVSync());
  addTearDown(controller.dispose);
  return (controller, tester.element(find.byType(SizedBox)));
}

void main() {
  testWidgets('scrolling down hides the bar, scrolling up brings it back', (
    tester,
  ) async {
    final (controller, context) = await _setUp(tester);
    controller.handle(_update(context, pixels: 200, delta: 30));
    expect(controller.hidden, greaterThan(0));
    controller.handle(_update(context, pixels: 330, delta: 130));
    expect(controller.hidden, 1);
    controller.handle(_update(context, pixels: 320, delta: -10));
    expect(controller.hidden, lessThan(1));
    controller.handle(_update(context, pixels: 200, delta: -120));
    expect(controller.hidden, 0);
    await tester.pumpAndSettle();
  });

  testWidgets('at the top of the list the bar is always shown', (tester) async {
    final (controller, context) = await _setUp(tester);
    controller.handle(_update(context, pixels: 100, delta: 100));
    expect(controller.hidden, greaterThan(0));
    controller.handle(_update(context, pixels: 0, delta: 40));
    expect(controller.hidden, 0);
    await tester.pumpAndSettle();
  });

  testWidgets('a horizontal scroller never moves the bar', (tester) async {
    final (controller, context) = await _setUp(tester);
    controller.handle(
      ScrollUpdateNotification(
        metrics: FixedScrollMetrics(
          minScrollExtent: 0,
          maxScrollExtent: 5000,
          pixels: 200,
          viewportDimension: 800,
          axisDirection: AxisDirection.right,
          devicePixelRatio: 1,
        ),
        context: context,
        scrollDelta: 80,
      ),
    );
    expect(controller.hidden, 0);
  });
}
