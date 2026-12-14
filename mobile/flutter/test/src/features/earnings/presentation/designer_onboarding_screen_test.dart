import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_screen.dart';
import 'package:apparule/src/features/earnings/presentation/payout_account_screen.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/button_state.dart';

/// C13 intro (D20): the create CTA is gated on the required identity
/// fields and every repository failure surfaces through `runAction` —
/// never a silent loading-flash reset (CLASS 4).
void main() {
  Future<EarningsRepositoryFake> bootToOnboarding(
    WidgetTester tester, {
    EarningsRepositoryFake? repository,
  }) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final earnings = repository ?? EarningsRepositoryFake();
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      earningsRepository: earnings,
    );
    routerOf(tester).go(const DesignerOnboardingRoute().location);
    await tester.pumpAndSettle();
    // The brand name starts empty; the terms are agreed before Create.
    await tester.enterText(find.byType(TextField).at(0), 'Temitope A.');
    await tester.tap(find.text('I agree to the Designer terms'));
    await tester.pumpAndSettle();
    return earnings;
  }

  testWidgets('the create CTA disables while either identity field is '
      'empty — an empty create can never fire', (tester) async {
    await bootToOnboarding(tester);

    expect(buttonEnabled(tester, 'Create Designer Profile'), isTrue);

    // Without the terms it cannot fire.
    await tester.tap(find.text('I agree to the Designer terms'));
    await tester.pumpAndSettle();
    expect(buttonEnabled(tester, 'Create Designer Profile'), isFalse);
    await tester.tap(find.text('I agree to the Designer terms'));
    await tester.pumpAndSettle();

    // Clearing the brand name kills the CTA (web "Display name is
    // required" parity, enforced by construction).
    await tester.enterText(find.byType(TextField).at(0), '');
    await tester.pumpAndSettle();
    expect(buttonEnabled(tester, 'Create Designer Profile'), isFalse);

    await tester.enterText(find.byType(TextField).at(0), 'Temitope A.');
    await tester.pumpAndSettle();
    expect(buttonEnabled(tester, 'Create Designer Profile'), isTrue);
  });

  testWidgets('a repository failure surfaces the shared toast and the '
      'typed form survives (D20 / CLASS 4)', (tester) async {
    final earnings = await bootToOnboarding(tester);
    earnings.failNext = Exception('server 500');

    await tester.enterText(find.byType(TextField).at(2), 'Sustainable fits');
    await tester.tap(find.text('Create Designer Profile'));
    await tester.pumpAndSettle();

    // The failure toasts; nothing navigates; the bio text survives.
    expect(find.text('Something went wrong — try again.'), findsOneWidget);
    expect(find.byType(PayoutAccountScreen), findsNothing);
    expect(find.text('Sustainable fits'), findsOneWidget);
    expect((await earnings.status()).enabled, isFalse);

    // The toast sits over the pinned button until it times out.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // Disarmed seam: the retry succeeds and hands off to the banking
    // form (B8 intro → banking).
    await tester.tap(find.text('Create Designer Profile'));
    await tester.pumpAndSettle();
    expect(find.byType(PayoutAccountScreen), findsOneWidget);
    expect((await earnings.status()).enabled, isTrue);
  });

  testWidgets('an account under 18 reads why, with no form and no button, '
      'on both Become a Designer and Payout Account', (tester) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      signedInViewer: const SignedInViewer(
        id: 'teen',
        username: 'teen',
        displayName: 'Teen',
      ),
    );
    for (final route in <String>[
      const DesignerOnboardingRoute().location,
      const PayoutAccountRoute().location,
    ]) {
      routerOf(tester).go(route);
      await tester.pumpAndSettle();
      expect(
        find.text('Designer accounts are for people aged 18 and over'),
        findsOneWidget,
      );
      expect(find.text('Create Designer Profile'), findsNothing);
      expect(find.byType(TextField), findsNothing);
      expect(find.byType(Button), findsNothing);
    }
  });

  testWidgets('an account the API never pays gets no banking line or form '
      'and lands on Earnings', (tester) async {
    final earnings = await bootToOnboarding(
      tester,
      repository: _NeverPaid(),
    );

    expect(
      find.textContaining('add banking details'),
      findsNothing,
    );
    await tester.tap(find.text('Create Designer Profile'));
    await tester.pumpAndSettle();

    expect(find.byType(PayoutAccountScreen), findsNothing);
    expect(find.byType(EarningsScreen), findsOneWidget);
    expect((await earnings.status()).enabled, isTrue);
  });
}

/// An account the API never pays (`GET /me` `designer.payouts_available`
/// false).
class _NeverPaid extends EarningsRepositoryFake {
  _NeverPaid() : super(resolveDelay: Duration.zero);

  @override
  Future<DesignerStatus> status() async =>
      (await super.status()).copyWith(payoutsAvailable: false);
}
