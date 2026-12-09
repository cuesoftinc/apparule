import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:apparule/src/features/earnings/presentation/designer_onboarding_screen.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_screen.dart';
import 'package:apparule/src/features/earnings/presentation/payout_account_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/button_state.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/screen_variants.dart';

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
    return earnings;
  }

  testWidgets('the create CTA disables while either identity field is '
      'empty — an empty create can never fire', (tester) async {
    await bootToOnboarding(tester);

    // Prefilled from the account: ready to go.
    expect(buttonEnabled(tester, 'Create Designer Profile'), isTrue);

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

  for (final variant in screenVariants) {
    testWidgets('draws the ${variant.name} frame', (tester) async {
      tester.view.physicalSize = const Size(390, 1800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpApp(
        reducedMotion: true,
        onPlatform(variant.platform, const DesignerOnboardingScreen()),
        themeMode: variant.mode,
        earningsRepository: EarningsRepositoryFake(),
      );
      await tester.pumpAndSettle();
      final ios = variant.platform == TargetPlatform.iOS;
      expect(
        find.byIcon(ios ? AppIcons.chevronLeft : AppIcons.arrowBack),
        findsOneWidget,
      );
      expect(find.text('Become a Designer'), findsOneWidget);
      expect(
        find.text(
          'Tell us about your brand. Your designer profile opens as soon as '
          'you create it.',
        ),
        findsOneWidget,
      );
      expect(find.text('Username'), findsOneWidget);
      expect(find.text('Brand Name'), findsOneWidget);
      expect(find.text('Bio'), findsOneWidget);
      expectCleanFrame(tester);
    });
  }
}

/// An account the API never pays (`GET /me` `designer.payouts_available`
/// false).
class _NeverPaid extends EarningsRepositoryFake {
  _NeverPaid() : super(resolveDelay: Duration.zero);

  @override
  Future<DesignerStatus> status() async =>
      (await super.status()).copyWith(payoutsAvailable: false);
}
