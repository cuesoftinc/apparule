import 'package:apparule/src/core/ui/app_surface.dart';
import 'package:apparule/src/core/ui/list_group.dart';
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

      testWidgets('a tap fires; without a handler the surface is inert', (
        tester,
      ) async {
        var taps = 0;
        await pumpComponent(tester, row(() => taps++), brightness: brightness);
        await tester.tap(find.text('Order row'));
        expect(taps, 1);

        await pumpComponent(tester, row(null), brightness: brightness);
        await tabFocus(tester);
        expect(focusRingOf(colors.focusRing), findsNothing);
        expect(find.bySemanticsLabel('Order'), findsNothing);
      });
    });
  }

}
