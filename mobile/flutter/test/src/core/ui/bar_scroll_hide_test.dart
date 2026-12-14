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

    const trigger = AppScrollTokens.shrinkTrigger;
    const back = AppScrollTokens.shrinkReturn;
    // A few dp: the trigger is short, and the bar starts with the first one.
    expect(trigger, lessThanOrEqualTo(8));
    expect(back, lessThanOrEqualTo(8));
    scroll(1);
    expect(controller.shrunk, greaterThan(0));
    scroll(trigger - 2);
    await tester.pumpAndSettle();
    expect(
      controller.shrunk,
      closeTo(AppScrollTokens.shrinkPreroll * (trigger - 1) / trigger, 0.01),
    );
    scroll(2);
    await tester.pumpAndSettle();
    expect(controller.shrunk, 1);
    // Up, but not yet the return distance: it stays tightened.
    scroll(-(back - 1));
    await tester.pumpAndSettle();
    expect(
      controller.shrunk,
      closeTo(1 - AppScrollTokens.shrinkPreroll * (back - 1) / back, 0.01),
    );
    scroll(-2);
    await tester.pumpAndSettle();
    expect(controller.shrunk, 0);
  });

  testWidgets('a flick and the momentum after a lift tighten it too', (
    tester,
  ) async {
    final (controller, context) = await _setUp(tester);
    ScrollUpdateNotification fast(
      double pixels,
      double delta, {
      bool drag = true,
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
      dragDetails: drag
          ? DragUpdateDetails(
              globalPosition: Offset.zero,
              sourceTimeStamp: Duration(milliseconds: _clock += 5),
            )
          : null,
    );
    // 90 dp in 5 ms: a flick.
    controller.handle(fast(300, 90));
    await tester.pumpAndSettle();
    expect(controller.shrunk, 1);
    // Momentum up after the lift carries no drag details: it returns.
    controller.handle(fast(200, -100, drag: false));
    await tester.pumpAndSettle();
    expect(controller.shrunk, 0);
    controller.handle(fast(600, 400, drag: false));
    await tester.pumpAndSettle();
    expect(controller.shrunk, 1);
  });

  testWidgets('the bounce past the end of the list leaves it tightened', (
    tester,
  ) async {
    final (controller, context) = await _setUp(tester);
    controller.handle(_update(context, pixels: 4990, delta: 40));
    await tester.pumpAndSettle();
    expect(controller.shrunk, 1);
    ScrollUpdateNotification past(double pixels, double delta) =>
        ScrollUpdateNotification(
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
    controller
      ..handle(past(5040, 50))
      ..handle(past(5000, -40));
    await tester.pumpAndSettle();
    expect(controller.shrunk, 1);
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
    // Three strokes of a third of the trigger, lifted between them.
    const stroke = AppScrollTokens.shrinkTrigger / 3;
    for (var i = 0; i < 2; i++) {
      scroll(stroke);
      lift();
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(controller.shrunk, greaterThan(0));
    expect(controller.shrunk, lessThan(1));
    scroll(stroke);
    await tester.pumpAndSettle();
    expect(controller.shrunk, 1);

    // After a pause with a half stroke, the bar goes back to rest.
    controller.reset();
    scroll(AppScrollTokens.shrinkTrigger / 2);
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

    // Finger jitter: 2 dp on, 1 dp back.
    for (var i = 0; i < AppScrollTokens.shrinkTrigger; i++) {
      scroll(2);
      scroll(-1);
    }
    await tester.pumpAndSettle();
    expect(controller.shrunk, greaterThan(0.95));
  });
}
