import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'pump_component.dart';

/// The Figma State axis (Default, Hover, Pressed, Focus, Disabled) in both
/// themes for one tappable component.
///
/// [build] makes the component with a handler (null = Disabled); [target]
/// finds the tappable surface. [hoverLayer] and [pressedLayer] pick the
/// state-layer colours (the theme overlays unless a provider overrides).
/// [wholeDim] says whether Disabled dims the whole component to 40% in a
/// theme (a Dark filled Button dims its face only, so its label stays
/// readable).
void stateSuite(
  String name,
  Widget Function(VoidCallback? onPressed) build,
  Finder Function() target, {
  Color Function(AppColors colors)? hoverLayer,
  Color Function(AppColors colors)? pressedLayer,
  Color Function(AppColors colors)? ringColor,
  bool Function(Brightness brightness)? wholeDim,
}) {
  for (final brightness in Brightness.values) {
    final colors = colorsOf(brightness);
    final hover = (hoverLayer ?? (c) => c.overlayHover)(colors);
    final pressed = (pressedLayer ?? (c) => c.overlayPressed)(colors);
    final ring = (ringColor ?? (c) => c.focusRing)(colors);
    final tag = brightness.name;

    group('$name states ($tag)', () {
      testWidgets('Default draws no state layer and no ring', (tester) async {
        await pumpComponent(tester, build(() {}), brightness: brightness);
        expect(fillOf(hover), findsNothing);
        expect(fillOf(pressed), findsNothing);
        expect(focusRingOf(ring), findsNothing);
      });

      testWidgets('Hover draws the hover layer', (tester) async {
        await pumpComponent(tester, build(() {}), brightness: brightness);
        await hoverOver(tester, target());
        expect(fillOf(hover), findsWidgets);
        expect(fillOf(pressed), findsNothing);
      });

      testWidgets('Pressed draws the pressed layer and releases', (
        tester,
      ) async {
        await pumpComponent(tester, build(() {}), brightness: brightness);
        final gesture = await pressDown(tester, target());
        expect(fillOf(pressed), findsWidgets);
        await gesture.up();
        await tester.pump(const Duration(milliseconds: 300));
        expect(fillOf(pressed), findsNothing);
      });

      testWidgets('Focus draws the 2 px focus ring', (tester) async {
        await pumpComponent(tester, build(() {}), brightness: brightness);
        await tabFocus(tester);
        expect(focusRingOf(ring), findsWidgets);
      });

      testWidgets('Disabled dims to 40 percent and ignores taps', (
        tester,
      ) async {
        var taps = 0;
        await pumpComponent(tester, build(null), brightness: brightness);
        expect(
          dimmedTo(tester, target(), 0.4),
          (wholeDim ?? (_) => true)(brightness),
        );
        await tester.tap(target(), warnIfMissed: false);
        await tester.pump();
        expect(taps, 0);
        await tabFocus(tester);
        expect(focusRingOf(ring), findsNothing);
        // Enabled counterpart fires.
        await pumpComponent(
          tester,
          build(() => taps++),
          brightness: brightness,
        );
        await tester.tap(target());
        await tester.pump();
        expect(taps, 1);
      });

      testWidgets('Enter activates the focused component', (tester) async {
        var taps = 0;
        await pumpComponent(
          tester,
          build(() => taps++),
          brightness: brightness,
        );
        await tabFocus(tester);
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pump();
        expect(taps, 1);
      });
    });
  }
}
