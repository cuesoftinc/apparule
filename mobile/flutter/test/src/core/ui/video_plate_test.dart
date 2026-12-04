import 'package:apparule/src/core/ui/action_rail.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/fit_readout.dart';
import 'package:apparule/src/core/ui/video_plate.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

Widget _plate({double progress = 0.38, bool slots = true}) => SizedBox(
  width: 393,
  height: 673,
  child: AppVideoPlate(
    designer: 'Atelier Zainab',
    city: 'Abuja',
    caption: 'Hand-woven aso oke agbada, made to your measurements.',
    price: '₦186,000',
    madeLabel: 'Made to Measure',
    progress: progress,
    fitReadout: slots
        ? const AppFitReadout(title: 'Fits You', detail: 'Bust 36.5 in')
        : null,
    actionRail: slots
        ? const AppActionRail(
            likes: '12.4k',
            comments: '248',
            saves: '2.1k',
            shares: '812',
            likeLabel: 'Like',
            commentLabel: 'Comment',
            saveLabel: 'Save',
            shareLabel: 'Share',
            liked: true,
          )
        : null,
  ),
);

void main() {
  group('AppVideoPlate', () {
    for (final brightness in Brightness.values) {
      testWidgets('caption panel, look info and progress '
          '(${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          _plate(),
          brightness: brightness,
          size: const Size(393, 673),
        );
        expect(find.text('Atelier Zainab'), findsOneWidget);
        expect(find.text('Abuja'), findsOneWidget);
        expect(find.text('₦186,000'), findsOneWidget);
        expect(
          tester.widget<AppBadge>(find.byType(AppBadge).last).label,
          'Made to Measure',
        );
        final heights = fillOf(colors.bgSurface).evaluate().map(
          (e) => tester.getSize(find.byElementPredicate((x) => x == e)).height,
        );
        expect(heights, contains(AppVideoPlate.panelHeight));
        expect(fillOf(colors.accentDefault), findsOneWidget);
        expect(fillOf(colors.lineHairline), findsWidgets);
      });
    }

    testWidgets('progress fills that fraction of the 3 px track', (
      tester,
    ) async {
      await pumpComponent(
        tester,
        _plate(progress: 0.5),
        size: const Size(393, 673),
      );
      final colors = colorsOf(Brightness.light);
      final fill = tester.getSize(fillOf(colors.accentDefault));
      expect(fill.height, 3);
      expect(fill.width, moreOrLessEquals(393 / 2, epsilon: 1));
    });

    testWidgets('the rail sits right of the panel top and clear of it', (
      tester,
    ) async {
      await pumpComponent(tester, _plate(), size: const Size(393, 673));
      final rail = tester.getRect(find.byType(AppActionRail));
      expect(rail.right, 393 - 16);
      expect(rail.bottom, lessThanOrEqualTo(673 - AppVideoPlate.panelHeight));
    });

    testWidgets('the optional slots can be left out', (tester) async {
      await pumpComponent(
        tester,
        _plate(slots: false),
        size: const Size(393, 673),
      );
      expect(find.byType(AppFitReadout), findsNothing);
      expect(find.byType(AppActionRail), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });
}
