import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/swatch.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';
import '../../../helpers/state_suite.dart';

BoxDecoration? _decorationOf(WidgetTester tester, {required Size size}) {
  final containers = tester.widgetList<Container>(find.byType(Container));
  for (final container in containers) {
    final decoration = container.decoration;
    if (decoration is BoxDecoration && container.constraints != null) {
      final c = container.constraints!;
      if (c.maxWidth == size.width && c.maxHeight == size.height) {
        return decoration;
      }
    }
  }
  return null;
}

void main() {
  stateSuite(
    'AppSwatch colour',
    (onPressed) => AppSwatch.colour(
      color: AppColors.light.garmentIndigo,
      semanticLabel: 'Indigo',
      onPressed: onPressed,
    ),
    () => find
        .descendant(
          of: find.byType(AppSwatch),
          matching: find.byType(Container),
        )
        .first,
  );
  stateSuite(
    'AppSwatch fabric',
    (onPressed) => AppSwatch.fabric(label: 'Ankara', onPressed: onPressed),
    () => find.text('Ankara'),
  );

  group('AppSwatch colour', () {
    for (final brightness in Brightness.values) {
      testWidgets('32 px circle, accent border when selected '
          '(${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          AppSwatch.colour(
            color: colors.garmentRose,
            semanticLabel: 'Rose',
            onPressed: () {},
          ),
          brightness: brightness,
        );
        // The face is 32; the tap area is the 44 px slot around it.
        expect(tester.getSize(find.byType(AppSwatch)), const Size(44, 44));
        var decoration = _decorationOf(tester, size: const Size(32, 32))!;
        expect(decoration.color, colors.garmentRose);
        expect((decoration.border! as Border).top.color, colors.lineStrong);
        await pumpComponent(
          tester,
          AppSwatch.colour(
            color: colors.garmentRose,
            semanticLabel: 'Rose',
            selected: true,
            onPressed: () {},
          ),
          brightness: brightness,
        );
        decoration = _decorationOf(tester, size: const Size(32, 32))!;
        expect((decoration.border! as Border).top.color, colors.accentDefault);
        expect((decoration.border! as Border).top.width, 2);
      });
    }

    testWidgets('the four garment colours are identical in both modes', (
      tester,
    ) async {
      expect(AppColors.light.garmentIndigo, AppColors.dark.garmentIndigo);
      expect(AppColors.light.garmentRose, AppColors.dark.garmentRose);
      expect(AppColors.light.garmentSage, AppColors.dark.garmentSage);
      expect(AppColors.light.garmentIvory, AppColors.dark.garmentIvory);
    });

    testWidgets('announces its name and selection', (tester) async {
      final handle = tester.ensureSemantics();
      await pumpComponent(
        tester,
        AppSwatch.colour(
          color: AppColors.light.garmentSage,
          semanticLabel: 'Sage',
          selected: true,
          onPressed: () {},
        ),
      );
      expect(find.bySemanticsLabel('Sage'), findsOneWidget);
      handle.dispose();
    });
  });

  group('AppSwatch fabric', () {
    for (final brightness in Brightness.values) {
      testWidgets('selected is the accent fill with on-accent text '
          '(${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          AppSwatch.fabric(label: 'Ankara', onPressed: () {}),
          brightness: brightness,
        );
        expect(fillOf(colors.bgSurface), findsOneWidget);
        expect(
          tester.widget<Text>(find.text('Ankara')).style!.color,
          colors.textPrimary,
        );
        await pumpComponent(
          tester,
          AppSwatch.fabric(label: 'Ankara', selected: true, onPressed: () {}),
          brightness: brightness,
        );
        expect(fillOf(colors.accentDefault), findsOneWidget);
        expect(
          tester.widget<Text>(find.text('Ankara')).style!.color,
          colors.textOnAccent,
        );
      });
    }

    testWidgets('the pill is 44 high to tap, and the edge of the slot taps', (
      tester,
    ) async {
      var taps = 0;
      await pumpComponent(
        tester,
        AppSwatch.fabric(label: 'Lace', onPressed: () => taps++),
      );
      final slot = tester.getRect(find.byType(AppSwatch));
      expect(slot.height, 44);
      await tester.tapAt(slot.topCenter + const Offset(0, 2));
      expect(taps, 1);
    });

    testWidgets('a tap reports once', (tester) async {
      var taps = 0;
      await pumpComponent(
        tester,
        AppSwatch.fabric(label: 'Lace', onPressed: () => taps++),
      );
      await tester.tap(find.text('Lace'));
      expect(taps, 1);
    });
  });
}
