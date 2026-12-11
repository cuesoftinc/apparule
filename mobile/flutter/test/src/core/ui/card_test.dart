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
