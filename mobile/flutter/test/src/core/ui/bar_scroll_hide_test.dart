import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/motion_tokens.dart';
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
  dragDetails: DragUpdateDetails(
    globalPosition: Offset.zero,
    sourceTimeStamp: Duration(milliseconds: _clock += 100),
  ),
);

/// A finger moving at about 100 to 300 dp per second.
int _clock = 0;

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

  testWidgets('the tab bar snaps after the trigger and back after the return', (
    tester,
  ) async {
    final (controller, context) = await _setUp(tester);
    double px = 100;
    void scroll(double delta) {
      px += delta;
      controller.handle(_update(context, pixels: px, delta: delta));
    }

    scroll(1);
    scroll(AppScrollTokens.shrinkTrigger - 2);
    await tester.pumpAndSettle();
    expect(controller.shrunk, closeTo(AppScrollTokens.shrinkPreroll, 0.01));
    expect(controller.shrunk, lessThan(0.2));
    scroll(2);
    await tester.pumpAndSettle();
    expect(controller.shrunk, 1);
    // Up, but not yet the return distance: it stays tightened.
    scroll(-(AppScrollTokens.shrinkReturn - 1));
    await tester.pumpAndSettle();
    expect(controller.shrunk, closeTo(1 - AppScrollTokens.shrinkPreroll, 0.01));
    scroll(-2);
    await tester.pumpAndSettle();
    expect(controller.shrunk, 0);
  });

  testWidgets('a flick and a lifted finger never tighten the tab bar', (
    tester,
  ) async {
    final (controller, context) = await _setUp(tester);
    // 90 dp in 20 ms: a flick.
    _clock = 1000;
    controller.handle(
      ScrollUpdateNotification(
        metrics: FixedScrollMetrics(
          minScrollExtent: 0,
          maxScrollExtent: 5000,
          pixels: 300,
          viewportDimension: 800,
          axisDirection: AxisDirection.down,
          devicePixelRatio: 1,
        ),
        context: context,
        scrollDelta: 90,
        dragDetails: DragUpdateDetails(
          globalPosition: Offset.zero,
          sourceTimeStamp: const Duration(milliseconds: 1000),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.shrunk, 0);
    // Momentum after the lift carries no drag details.
    controller.handle(
      ScrollUpdateNotification(
        metrics: FixedScrollMetrics(
          minScrollExtent: 0,
          maxScrollExtent: 5000,
          pixels: 700,
          viewportDimension: 800,
          axisDirection: AxisDirection.down,
          devicePixelRatio: 1,
        ),
        context: context,
        scrollDelta: 400,
      ),
    );
    await tester.pumpAndSettle();
    expect(controller.shrunk, 0);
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

  testWidgets('short strokes add up, and a pause lets the nudge go', (
    tester,
  ) async {
    final (controller, context) = await _setUp(tester);
    double px = 100;
    void scroll(double delta) {
      px += delta;
      controller.handle(_update(context, pixels: px, delta: delta));
    }

    void lift() => controller.handle(
      ScrollEndNotification(
        metrics: FixedScrollMetrics(
          minScrollExtent: 0,
          maxScrollExtent: 5000,
          pixels: px,
          viewportDimension: 800,
          axisDirection: AxisDirection.down,
          devicePixelRatio: 1,
        ),
        context: context,
      ),
    );
    // Three 12 dp strokes with the finger lifted between them.
    for (var i = 0; i < 2; i++) {
      scroll(12);
      lift();
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(controller.shrunk, greaterThan(0));
    scroll(12);
    await tester.pumpAndSettle();
    expect(controller.shrunk, 1);

    // After a pause with a half stroke, the bar goes back to rest.
    controller.reset();
    scroll(14);
    lift();
    await tester.pump(AppDurationTokens.shrinkMemory);
    await tester.pumpAndSettle();
    expect(controller.shrunk, 0);
  });

  testWidgets('a small step back does not restart the distance', (
    tester,
  ) async {
    final (controller, context) = await _setUp(tester);
    double px = 100;
    void scroll(double delta) {
      px += delta;
      controller.handle(_update(context, pixels: px, delta: delta));
    }

    for (var i = 0; i < 6; i++) {
      scroll(8);
      scroll(-2);
    }
    await tester.pumpAndSettle();
    expect(controller.shrunk, greaterThan(0.95));
  });
}
