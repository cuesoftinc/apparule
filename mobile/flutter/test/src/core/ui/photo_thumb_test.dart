import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/photo_slot.dart';
import 'package:apparule/src/core/ui/photo_thumb.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

Widget _thumb(AppPhotoStatus status) => SizedBox(
  width: 171,
  child: AppPhotoThumb(
    photoLabel: 'Front Photo',
    resultLabel: status == AppPhotoStatus.passed
        ? 'All Checks Passed'
        : '1 Check to Fix',
    status: status,
  ),
);

void main() {
  group('AppPhotoThumb', () {
    for (final brightness in Brightness.values) {
      testWidgets('Passed pairs the photo badge with a green result '
          '(${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          _thumb(AppPhotoStatus.passed),
          brightness: brightness,
        );
        final badges = tester
            .widgetList<AppBadge>(find.byType(AppBadge))
            .toList();
        expect(badges.map((b) => b.label), <String>[
          'Front Photo',
          'All Checks Passed',
        ]);
        expect(badges.first.kind, AppBadgeKind.neutral);
        expect(badges.last.kind, AppBadgeKind.fitsYou);
        expect(fillOf(colors.stateFitsTint), findsOneWidget);
        expect(find.byType(AppPhotoSlot), findsOneWidget);
      });

      testWidgets('Fix draws the tight result (${brightness.name})', (
        tester,
      ) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          _thumb(AppPhotoStatus.fix),
          brightness: brightness,
        );
        expect(
          tester.widgetList<AppBadge>(find.byType(AppBadge)).last.kind,
          AppBadgeKind.tight,
        );
        expect(fillOf(colors.stateTightTint), findsOneWidget);
        expect(find.text('1 Check to Fix'), findsOneWidget);
      });
    }

    testWidgets('the photo is 186 px high and stretches to its width', (
      tester,
    ) async {
      await pumpComponent(tester, _thumb(AppPhotoStatus.passed));
      expect(tester.getSize(find.byType(AppPhotoThumb)).width, 171);
      final photo = tester.getSize(
        find.byWidgetPredicate(
          (widget) => widget is SizedBox && widget.height == 186,
        ),
      );
      expect(photo, const Size(171, 186));
    });
  });
}
