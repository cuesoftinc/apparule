import 'package:apparule/src/core/ui/app_surface.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  for (final brightness in Brightness.values) {
    final colors = colorsOf(brightness);
    final tag = brightness.name;

    Widget row(VoidCallback? onPressed) => SizedBox(
      width: 353,
      child: AppSurface(
        onPressed: onPressed,
        semanticLabel: 'Order',
        child: const Text('Order row'),
      ),
    );

    group('AppSurface states ($tag)', () {
      testWidgets('Default draws no state layer and no ring', (tester) async {
        await pumpComponent(tester, row(() {}), brightness: brightness);
        expect(fillOf(colors.overlayHover), findsNothing);
        expect(fillOf(colors.overlayPressed), findsNothing);
        expect(focusRingOf(colors.focusRing), findsNothing);
      });

      testWidgets('Hover draws the hover layer', (tester) async {
        await pumpComponent(tester, row(() {}), brightness: brightness);
        await hoverOver(tester, find.text('Order row'));
        expect(fillOf(colors.overlayHover), findsWidgets);
      });

      testWidgets('Pressed draws the pressed layer and releases', (
        tester,
      ) async {
        await pumpComponent(tester, row(() {}), brightness: brightness);
        final gesture = await pressDown(tester, find.text('Order row'));
        expect(fillOf(colors.overlayPressed), findsWidgets);
        await gesture.up();
        await tester.pump(const Duration(milliseconds: 300));
        expect(fillOf(colors.overlayPressed), findsNothing);
      });

      testWidgets('Focus draws the 2 px focus ring', (tester) async {
        await pumpComponent(tester, row(() {}), brightness: brightness);
        await tabFocus(tester);
        expect(focusRingOf(colors.focusRing), findsWidgets);
      });

      testWidgets('a tap fires; without a handler the surface is inert', (
        tester,
      ) async {
        var taps = 0;
        await pumpComponent(
          tester,
          row(() => taps++),
          brightness: brightness,
        );
        await tester.tap(find.text('Order row'));
        expect(taps, 1);

        await pumpComponent(tester, row(null), brightness: brightness);
        await tabFocus(tester);
        expect(focusRingOf(colors.focusRing), findsNothing);
        expect(find.bySemanticsLabel('Order'), findsNothing);
      });
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('AppSurface draws the surface fill and hairline '
        '(${brightness.name})', (tester) async {
      final colors = colorsOf(brightness);
      await pumpComponent(
        tester,
        const SizedBox(
          width: 353,
          child: AppSurface(child: Text('Plain card')),
        ),
        brightness: brightness,
      );

      expect(fillOf(colors.bgSurface), findsOneWidget);
      final box = tester.widget<DecoratedBox>(fillOf(colors.bgSurface));
      final decoration = box.decoration as BoxDecoration;
      expect(
        (decoration.border! as Border).top.color,
        colors.lineHairline,
      );
    });
  }

  testWidgets('AppSectionLabel reads as a label', (tester) async {
    await pumpComponent(tester, const AppSectionLabel('Recent Activity'));
    expect(find.text('Recent Activity'), findsOneWidget);
  });
}
