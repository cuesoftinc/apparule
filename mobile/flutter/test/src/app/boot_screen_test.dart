import 'package:apparule/src/app/boot_screen.dart';
import 'package:apparule/src/core/ui/splash_mark.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/notched.dart';
import '../../helpers/pump_app.dart';
import '../../helpers/reduced_motion.dart';

void main() {
  group('BootScreen', () {
    testWidgets('renders the standalone mark with no spinner at first '
        'frame', (tester) async {
      await tester.pumpApp(const BootScreen());

      expect(find.byType(SplashMark), findsOneWidget);
      expect(
        tester.getSize(find.byType(SplashMark)),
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
      final centre = tester.getCenter(find.byType(SplashMark));
      expect(centre, const Offset(195, 422));

      await tester.pump(kBootSpinnerDelay + const Duration(milliseconds: 50));
      expect(tester.getCenter(find.byType(SplashMark)), centre);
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

    group('splash animation', () {
      // The ring layer is painted first, the a glyph over it.
      ({double ring, double a}) layers(WidgetTester tester) {
        final opacities = tester
            .widgetList<Opacity>(
              find.descendant(
                of: find.byType(SplashMark),
                matching: find.byType(Opacity),
              ),
            )
            .map((o) => o.opacity)
            .toList();
        expect(opacities, hasLength(2));
        return (ring: opacities[0], a: opacities[1]);
      }

      testWidgets('starts on the bare ground and settles in 720 ms', (
        tester,
      ) async {
        await tester.pumpApp(const BootScreen());
        expect(layers(tester), (ring: 0.0, a: 0.0));

        // The a glyph is in at 250 ms, the ring at 420 ms.
        await tester.pump(kSplashMarkInDuration);
        expect(layers(tester).a, 1);
        expect(layers(tester).ring, allOf(greaterThan(0), lessThan(1)));
        await tester.pump(const Duration(milliseconds: 170));
        expect(layers(tester).ring, 1);

        // One highlight band sweeps the mark between 420 and 720 ms.
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.byType(ShaderMask), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 150));
        expect(find.byType(ShaderMask), findsNothing);
        expect(layers(tester), (ring: 1.0, a: 1.0));
      });

      testWidgets('scales the a glyph from 88 percent to 100', (tester) async {
        double scaleOf() => tester
            .widget<Transform>(
              find.descendant(
                of: find.byType(SplashMark),
                matching: find.byType(Transform),
              ),
            )
            .transform
            .entry(0, 0);

        await tester.pumpApp(const BootScreen());
        expect(scaleOf(), closeTo(kSplashStartScale, 0.001));
        await tester.pump(kSplashMarkInDuration);
        expect(scaleOf(), closeTo(1, 0.001));
      });

      testWidgets('Reduce Motion shows the final mark at once', (tester) async {
        disableTestAnimations(tester);
        await tester.pumpApp(const BootScreen());
        expect(layers(tester), (ring: 1.0, a: 1.0));
        expect(
          tester
              .widget<Transform>(
                find.descendant(
                  of: find.byType(SplashMark),
                  matching: find.byType(Transform),
                ),
              )
              .transform
              .entry(0, 0),
          1,
        );
        await tester.pump(const Duration(milliseconds: 500));
        expect(find.byType(ShaderMask), findsNothing);
      });
    });

    testWidgets('keeps content clear of display-cutout insets', (tester) async {
      applyNotchedView(tester);
      await tester.pumpApp(const BootScreen());
      await expectContentClearOfTopInsets(tester);
    });
  });
}
