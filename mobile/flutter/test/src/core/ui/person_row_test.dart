import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/follow_chip.dart';
import 'package:apparule/src/core/ui/person_row.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';

PersonRow _row(
  String name, {
  String? meta,
  bool? following,
  VoidCallback? onPressed,
  VoidCallback? onFollowTap,
  Widget? trailing,
  bool? selected,
}) => PersonRow(
  name: name,
  meta: meta,
  followLabel: 'Follow',
  followingLabel: 'Following',
  following: following,
  onPressed: onPressed,
  onFollowTap: onFollowTap,
  trailing: trailing,
  selected: selected,
);

void main() {
  group('PersonRow', () {
    testWidgets('renders name + meta and routes the row and chip taps '
        'distinctly', (tester) async {
      var followed = 0;
      var followingTapped = 0;
      var opened = 0;
      await tester.pumpApp(
        Column(
          children: <Widget>[
            _row(
              'maisonadaora',
              meta: 'Adaora Okafor · designer',
              following: true,
              onPressed: () => opened++,
              onFollowTap: () => followingTapped++,
            ),
            _row(
              'iyabo.asooke',
              meta: 'Iyabo Aso-Oke House · designer',
              following: false,
              onFollowTap: () => followed++,
            ),
            _row('chloe.mr', meta: 'Chloe Mensah-Roberts'),
          ],
        ),
      );

      expect(find.text('maisonadaora'), findsOneWidget);
      expect(find.text('Adaora Okafor · designer'), findsOneWidget);
      expect(find.text('Following'), findsOneWidget);
      expect(find.text('Follow'), findsOneWidget);
      expect(find.byType(FollowChip), findsNWidgets(2));

      await tester.tap(find.text('Following'));
      expect(followingTapped, 1);
      expect(followed, 0);

      await tester.tap(find.text('Follow'));
      expect(followed, 1);

      await tester.tap(find.text('maisonadaora'));
      expect(opened, 1);
    });

    testWidgets('sits on the 20 page margin and its Follow is a 44 target', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(390, 844)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpApp(
        _row('iyabo.asooke', following: false, onFollowTap: () {}),
      );

      final row = tester.getRect(find.byType(PersonRow));
      final avatar = tester.getRect(find.byType(Avatar).first);
      expect(avatar.left - row.left, 20);
      final button = tester.getRect(find.byType(FollowChip));
      expect(row.right - button.right, 20);
      expect(button.height, greaterThanOrEqualTo(44));
    });

    testWidgets('a trailing slot replaces the chip and a pick row shows its '
        'check', (tester) async {
      var taps = 0;
      await tester.pumpApp(
        _row(
          'chloe.mr',
          selected: true,
          onPressed: () => taps++,
          trailing: const PersonCheck(selected: true),
        ),
      );

      expect(find.byType(PersonCheck), findsOneWidget);
      expect(find.byType(FollowChip), findsNothing);
      await tester.tap(find.text('chloe.mr'));
      expect(taps, 1);
    });
  });
}
