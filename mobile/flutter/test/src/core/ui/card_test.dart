import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/card.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';
import '../../../helpers/state_suite.dart';

AppLookCard _card(VoidCallback? onPressed, {AppBadge? badge}) => AppLookCard(
  title: 'Ankara Wrap Dress',
  designer: 'Ada Studio',
  price: '₦48,000',
  badge: badge,
  onPressed: onPressed,
);

void main() {
  stateSuite(
    'AppLookCard',
    (onPressed) => SizedBox(width: 400, child: _card(onPressed)),
    () => find.text('Ankara Wrap Dress'),
  );

  group('AppLookCard', () {
    for (final brightness in Brightness.values) {
      testWidgets('draws title, designer, price and badge '
          '(${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          SizedBox(
            width: 184,
            child: _card(
              () {},
              badge: const AppBadge(
                label: 'Fits You',
                kind: AppBadgeKind.fitsYou,
              ),
            ),
          ),
          brightness: brightness,
        );
        expect(find.text('Ankara Wrap Dress'), findsOneWidget);
        expect(find.text('Ada Studio'), findsOneWidget);
        expect(find.text('₦48,000'), findsOneWidget);
        expect(find.byType(AppBadge), findsOneWidget);
        expect(fillOf(colors.bgSurface), findsWidgets);
        expect(
          tester.widget<Text>(find.text('Ada Studio')).style!.color,
          colors.textSecondary,
        );
      });
    }

    testWidgets('no badge draws none and the media area is 124 px', (
      tester,
    ) async {
      await pumpComponent(tester, SizedBox(width: 184, child: _card(() {})));
      expect(find.byType(AppBadge), findsNothing);
      final media = tester.getSize(
        find.byWidgetPredicate(
          (widget) => widget is SizedBox && widget.height == 124,
        ),
      );
      expect(media.height, 124);
    });

    testWidgets('a tap reports once', (tester) async {
      var taps = 0;
      await pumpComponent(
        tester,
        SizedBox(width: 184, child: _card(() => taps++)),
      );
      await tester.tap(find.text('Ankara Wrap Dress'));
      await tester.pump();
      expect(taps, 1);
    });
  });
}
