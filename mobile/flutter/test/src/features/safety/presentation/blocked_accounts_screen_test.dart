import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/presentation/blocked_accounts_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

/// Blocked Accounts: the list newest first, Unblock, the empty state and
/// the error with Try Again.
void main() {
  late SafetyRepositoryFake safety;

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      const BlockedAccountsScreen(),
      safetyRepository: safety,
      reducedMotion: true,
    );
    await tester.pumpAndSettle();
  }

  setUp(() => safety = SafetyRepositoryFake());

  testWidgets('lists every blocked account, newest first', (tester) async {
    await safety.block('noor');
    await safety.block('kente.house');
    await pump(tester);

    expect(find.text('Blocked Accounts'), findsWidgets);
    final noor = tester.getTopLeft(find.text('@noor')).dy;
    final kente = tester.getTopLeft(find.text('@kente.house')).dy;
    expect(kente, lessThan(noor));
    expect(find.widgetWithText(Button, 'Unblock'), findsNWidgets(2));
  });

  testWidgets('a row sits on the 20 margin and Unblock is a 44 target', (
    tester,
  ) async {
    await safety.block('noor');
    await pump(tester);

    final avatar = tester.getRect(find.byType(Avatar).first);
    expect(avatar.left, 20);
    final unblock = tester.getRect(find.widgetWithText(Button, 'Unblock'));
    expect(393 - unblock.right, 20);
    expect(unblock.height, greaterThanOrEqualTo(44));
  });

  testWidgets('Unblock unblocks the account and drops its row', (tester) async {
    await safety.block('noor');
    await safety.block('kente.house');
    await pump(tester);

    final row = find.ancestor(
      of: find.text('@noor'),
      matching: find.byType(Row),
    );
    await tester.tap(
      find.descendant(
        of: row.first,
        matching: find.widgetWithText(Button, 'Unblock'),
      ),
    );
    await tester.pumpAndSettle();

    expect(await safety.isBlocked('noor'), isFalse);
    expect(await safety.isBlocked('kente.house'), isTrue);
    expect(find.text('@noor'), findsNothing);
    expect(find.text('You unblocked @noor'), findsOneWidget);
  });

  testWidgets('a failed unblock keeps the row and says so', (tester) async {
    await safety.block('noor');
    await pump(tester);

    safety.failNext = StateError('offline');
    await tester.tap(find.widgetWithText(Button, 'Unblock'));
    await tester.pumpAndSettle();

    expect(await safety.isBlocked('noor'), isTrue);
    expect(find.text('@noor'), findsOneWidget);
    expect(find.text('Couldn’t unblock @noor. Try again.'), findsOneWidget);
  });

  testWidgets('nobody blocked shows the empty state', (tester) async {
    await pump(tester);
    expect(find.text('No blocked accounts'), findsOneWidget);
    expect(find.widgetWithText(Button, 'Unblock'), findsNothing);
  });

  testWidgets('a failed read shows the error and Try Again reloads', (
    tester,
  ) async {
    await safety.block('noor');
    safety.failNext = StateError('offline');
    await pump(tester);
    expect(find.text('Couldn’t load blocked accounts'), findsOneWidget);
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(find.text('@noor'), findsOneWidget);
  });
}
