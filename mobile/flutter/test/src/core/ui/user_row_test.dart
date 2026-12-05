import 'package:apparule/src/core/ui/user_row.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';

void main() {
  group('UserRow', () {
    testWidgets('renders username + meta and routes the MI-7 trailing '
        'taps distinctly', (tester) async {
      var followed = 0;
      var followingTapped = 0;
      var opened = 0;
      await tester.pumpApp(
        Column(
          children: <Widget>[
            UserRow(
              username: 'maisonadaora',
              meta: 'Adaora Okafor · designer',
              verified: true,
              trailing: UserRowTrailing.following,
              onTap: () => opened++,
              onFollow: () => followed++,
              onFollowingTap: () => followingTapped++,
            ),
            UserRow(
              username: 'iyabo.asooke',
              meta: 'Iyabo Aso-Oke House · designer',
              trailing: UserRowTrailing.follow,
              onFollow: () => followed++,
            ),
            const UserRow(username: 'chloe.mr', meta: 'Chloe Mensah-Roberts'),
          ],
        ),
      );

      expect(find.text('maisonadaora'), findsOneWidget);
      expect(find.text('Adaora Okafor · designer'), findsOneWidget);
      expect(find.text('Following'), findsOneWidget);
      expect(find.text('Follow'), findsOneWidget);

      // `none` renders no trailing control at all.
      expect(find.text('chloe.mr'), findsOneWidget);

      await tester.tap(find.text('Following'));
      expect(followingTapped, 1);
      expect(followed, 0);

      await tester.tap(find.text('Follow'));
      expect(followed, 1);

      await tester.tap(find.text('maisonadaora'));
      expect(opened, 1);
    });

    group('prop-contract (CLASS 3): null handler ⇒ no control', () {
      testWidgets(
        'a trailing axis without its handler renders no '
        'button (a Follow that cannot follow is a dead affordance)', //
        (tester) async {
          await tester.pumpApp(
            const Column(
              children: <Widget>[
                UserRow(
                  username: 'iyabo.asooke',
                  trailing: UserRowTrailing.follow,
                ),
                UserRow(
                  username: 'maisonadaora',
                  trailing: UserRowTrailing.following,
                ),
              ],
            ),
          );

          expect(find.text('Follow'), findsNothing);
          expect(find.text('Following'), findsNothing);
        },
      );
    });
  });
}
