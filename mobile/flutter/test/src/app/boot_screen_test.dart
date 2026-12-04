import 'package:apparule/src/app/boot_screen.dart';
import 'package:apparule/src/core/ui/brand_mark.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/notched.dart';
import '../../helpers/pump_app.dart';

void main() {
  group('BootScreen', () {
    testWidgets('renders the standalone mark with no spinner at first '
        'frame', (tester) async {
      await tester.pumpApp(const BootScreen());

      expect(find.byType(BrandMark), findsOneWidget);
      expect(
        tester.getSize(find.byType(BrandMark)),
        const Size.square(kBootMarkSize),
      );
      expect(find.byType(CircularProgressIndicator), findsNothing);
    });

    testWidgets('centres the mark on the native splash ground, spinner '
        'slot or not', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpApp(const BootScreen());
      final centre = tester.getCenter(find.byType(BrandMark));
      expect(centre, const Offset(195, 422));

      await tester.pump(kBootSpinnerDelay + const Duration(milliseconds: 50));
      expect(tester.getCenter(find.byType(BrandMark)), centre);
    });

    testWidgets('sits on the splash ground in Light and Dark', (tester) async {
      await tester.pumpApp(const BootScreen());
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        const Color(0xFFEEF1F6),
      );

      await tester.pumpApp(const BootScreen(), themeMode: ThemeMode.dark);
      // The theme eases over 200 ms; stop short of the spinner delay.
      await tester.pump(const Duration(milliseconds: 250));
      expect(
        tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
        const Color(0xFF1B2130),
      );
    });

    testWidgets('admits the spinner only past kBootSpinnerDelay', (
      tester,
    ) async {
      await tester.pumpApp(const BootScreen());
      await tester.pump(kBootSpinnerDelay - const Duration(milliseconds: 50));
      expect(find.byType(CircularProgressIndicator), findsNothing);

      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
    });

    testWidgets('keeps content clear of display-cutout insets', (tester) async {
      applyNotchedView(tester);
      await tester.pumpApp(const BootScreen());
      await expectContentClearOfTopInsets(tester);
    });
  });
}
