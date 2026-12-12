import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/press/data/press_repository.dart';
import 'package:apparule/src/features/press/domain/press_models.dart';
import 'package:apparule/src/features/press/presentation/staff_verifications_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../helpers/capabilities_override.dart';
import '../../../helpers/pump_app.dart';

PressRepository _repo(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(StaffVerificationsScreen)),
).read(pressRepositoryProvider);

void _phone(WidgetTester tester) {
  tester.view
    ..physicalSize = const Size(393, 1400)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Future<void> _open(WidgetTester tester) async {
  _phone(tester);
  await tester.pumpApp(const StaffVerificationsScreen());
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('lists the pending press accounts with the outlet details', (
    tester,
  ) async {
    await _open(tester);
    expect(find.text('Verification Queue'), findsWidgets);
    expect(find.text('Lagos Style Weekly'), findsOneWidget);
    expect(find.text('Fashion editor'), findsOneWidget);
    expect(find.text('Nigeria'), findsOneWidget);
    expect(find.text('https://lagosstyleweekly.example'), findsOneWidget);
    expect(
      find.text(
        'Note from the applicant: Staff badge and masthead page attached.',
      ),
      findsOneWidget,
    );
    expect(find.text('Open Proof Link'), findsOneWidget);
    // The verified outlet is not in the pending list.
    expect(find.text('Accra Runway Review'), findsNothing);
  });

  testWidgets('the Buyers tab lists company details', (tester) async {
    await _open(tester);
    await tester.tap(find.text('Buyers'));
    await tester.pumpAndSettle();
    expect(find.text('Maison Nova Boutique'), findsOneWidget);
    expect(find.text('Boutique'), findsOneWidget);
    expect(find.text('Accra, Ghana'), findsOneWidget);
    expect(find.text('Lagos Style Weekly'), findsNothing);
  });

  testWidgets(
    'a state chip lists the accounts in that state, with no buttons',
    (tester) async {
      await _open(tester);
      await tester.tap(find.widgetWithText(AppChip, 'Verified'));
      await tester.pumpAndSettle();
      expect(find.text('Accra Runway Review'), findsOneWidget);
      expect(find.widgetWithText(Button, 'Approve'), findsNothing);
      expect(find.widgetWithText(Button, 'Reject'), findsNothing);
    },
  );

  testWidgets('Approve verifies the account and drops it from the queue', (
    tester,
  ) async {
    await _open(tester);
    await tester.tap(find.widgetWithText(Button, 'Approve'));
    await tester.pumpAndSettle();
    expect(find.text('Account approved'), findsOneWidget);
    expect(find.text('Lagos Style Weekly'), findsNothing);
    expect(find.text('No accounts in this list'), findsOneWidget);
    final done = (await _repo(tester).staffQueuePage(
      kind: VerificationKind.press,
      state: VerificationStatus.verified,
    )).items;
    expect(done.map((i) => i.person.username), contains('amara.okafor'));
    expect(
      done
          .firstWhere((i) => i.person.username == 'amara.okafor')
          .person
          .pressVerified,
      isTrue,
    );
  });

  testWidgets('Reject cannot be sent without a reason', (tester) async {
    await _open(tester);
    await tester.tap(find.widgetWithText(Button, 'Reject'));
    await tester.pumpAndSettle();
    final send = find.widgetWithText(Button, 'Reject Account');
    expect(tester.widget<Button>(send).onPressed, isNull);
    await tester.enterText(find.byType(EditableText), '   ');
    await tester.pump();
    expect(tester.widget<Button>(send).onPressed, isNull);

    await tester.enterText(find.byType(EditableText), 'Masthead page missing');
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();
    expect(find.text('Account rejected'), findsOneWidget);
    final rejected = (await _repo(tester).staffQueuePage(
      kind: VerificationKind.press,
      state: VerificationStatus.rejected,
    )).items;
    expect(rejected.single.verification.decisionNote, 'Masthead page missing');
  });

  testWidgets('a failed decision says so and keeps the account waiting', (
    tester,
  ) async {
    await _open(tester);
    (_repo(tester) as dynamic).failNext = StateError('offline');
    await tester.tap(find.widgetWithText(Button, 'Approve'));
    await tester.pumpAndSettle();
    expect(
      find.text('Couldn’t save the decision — try again.'),
      findsOneWidget,
    );
    expect(find.text('Lagos Style Weekly'), findsOneWidget);
  });

  testWidgets('a deployment without press and buyer accounts shows no queue', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpApp(
      const StaffVerificationsScreen(),
      overrides: <Override>[
        capabilitiesAre(const Capabilities(pressBuyers: false)),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.text('Lagos Style Weekly'), findsNothing);
    expect(
      find.text('Press and buyer accounts aren’t available yet'),
      findsOneWidget,
    );
  });
}
