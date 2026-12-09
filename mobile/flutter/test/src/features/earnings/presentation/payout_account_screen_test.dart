import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_select.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/earnings/domain/earnings_exception.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:apparule/src/features/earnings/presentation/payout_account_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/button_state.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/screen_variants.dart';

/// Where the profile's country leaves payouts: [answer] is served, or a
/// throw once when [fails].
class _Where extends EarningsRepositoryFake {
  _Where(this.answer, {this.fails = 0})
    : super(viewer: 'maisonadaora', resolveDelay: Duration.zero);

  final PayoutBanks answer;
  int fails;
  int reads = 0;
  int dashboardLinks = 0;

  @override
  Future<Uri> connectDashboardLink() {
    dashboardLinks++;
    return super.connectDashboardLink();
  }

  @override
  Future<PayoutBanks> banks() async {
    reads++;
    if (fails > 0) {
      fails--;
      throw StateError('offline');
    }
    return answer;
  }
}

/// Payout account: the bank select is a designed sheet (never a native
/// select) and the Paystack resolution states read in the Figma surfaces.
void main() {
  Future<void> pumpWith(WidgetTester tester, _Where earnings) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      const PayoutAccountScreen(),
      earningsRepository: earnings,
    );
    await tester.pumpAndSettle();
  }

  void expectNoForm() {
    expect(find.byType(AppSelectField), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('Save Payout Account'), findsNothing);
  }

  testWidgets('a profile with no country asks for it instead of offering a '
      'bank list', (tester) async {
    await pumpWith(
      tester,
      _Where(
        const PayoutBanks(
          country: null,
          available: false,
          banks: <BankOption>[],
        ),
      ),
    );
    expectNoForm();
    expect(find.text('Add your country to set up payouts'), findsOneWidget);
    expect(find.text('Edit Profile'), findsOneWidget);
  });

  testWidgets('a country payouts do not reach yet says so, with no bank '
      'list that could never be submitted', (tester) async {
    await pumpWith(
      tester,
      _Where(
        const PayoutBanks(
          country: 'GH',
          available: false,
          banks: <BankOption>[],
        ),
      ),
    );
    expectNoForm();
    expect(find.text('Payouts aren’t available in Ghana yet'), findsOneWidget);
  });

  for (final (state, badge, action) in <(ConnectState, String, String)>[
    (ConnectState.none, 'Not set up', 'Set Up Payouts'),
    (ConnectState.pending, 'Pending', 'Continue Setup'),
    (ConnectState.needsInfo, 'Needs info', 'Update Details'),
    (ConnectState.active, 'Active', 'Done'),
  ]) {
    testWidgets('a country paid through Stripe shows its Connect status '
        '($badge) and action, never a bank form', (tester) async {
      final earnings = _Where(
        const PayoutBanks(
          country: 'US',
          available: false,
          banks: <BankOption>[],
          route: PayoutRoute.stripe,
        ),
      )..connectState = state;
      await pumpWith(tester, earnings);
      expectNoForm();
      expect(find.text(badge), findsOneWidget);
      expect(find.text(action), findsOneWidget);
      if (state == ConnectState.active) {
        expect(find.text('Set Up Payouts'), findsNothing);
      }
      // The Stripe dashboard opens once an account exists, never before.
      expect(
        find.text('Open Stripe Dashboard'),
        state == ConnectState.none ? findsNothing : findsOneWidget,
      );
    });
  }

  testWidgets('Open Stripe Dashboard asks for a one-time dashboard link', (
    tester,
  ) async {
    final earnings = _Where(
      const PayoutBanks(
        country: 'US',
        available: false,
        banks: <BankOption>[],
        route: PayoutRoute.stripe,
      ),
    )..connectState = ConnectState.active;
    await pumpWith(tester, earnings);
    await tester.tap(find.text('Open Stripe Dashboard'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(earnings.dashboardLinks, 1);
  });

  testWidgets('a list that failed to load offers Try Again, which reads it '
      'again', (tester) async {
    final earnings = _Where(
      const PayoutBanks(
        country: 'NG',
        available: true,
        banks: EarningsRepositoryFake.bankOptions,
      ),
      fails: 1,
    );
    await pumpWith(tester, earnings);
    expectNoForm();
    expect(find.text('Your banks couldn’t be loaded'), findsOneWidget);
    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(earnings.reads, 2);
    expect(find.byType(AppSelectField), findsOneWidget);
    await tester.tap(find.byType(AppSelectField));
    await tester.pumpAndSettle();
    expect(find.text('GTBank'), findsOneWidget);
  });

  Future<void> pump(WidgetTester tester, {ScreenVariant? variant}) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      variant == null
          ? const PayoutAccountScreen()
          : onPlatform(variant.platform, const PayoutAccountScreen()),
      themeMode: variant?.mode ?? ThemeMode.light,
      earningsRepository: EarningsRepositoryFake(
        viewer: 'maisonadaora',
        resolveDelay: Duration.zero,
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pickGtBank(WidgetTester tester) async {
    await tester.tap(find.byType(AppSelectField));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GTBank').last);
    await tester.pumpAndSettle();
  }

  testWidgets('the bank select opens a sheet of choice rows and the pick '
      'lands in the field', (tester) async {
    await pump(tester);
    expect(find.byType(DropdownButton<Object>), findsNothing);
    await tester.tap(find.byType(AppSelectField));
    await tester.pumpAndSettle();
    expect(find.text('GTBank'), findsOneWidget);

    await tester.tap(find.text('GTBank'));
    await tester.pumpAndSettle();
    expect(find.text('Select your bank'), findsNothing);
    expect(find.text('GTBank'), findsOneWidget);
  });

  testWidgets('Save stays disabled until the account resolves, then saves', (
    tester,
  ) async {
    await pump(tester);
    expect(buttonEnabled(tester, 'Save Payout Account'), isFalse);

    await pickGtBank(tester);
    await tester.enterText(find.byType(TextField), '0123456789');
    await tester.pumpAndSettle();

    expect(find.text('Account name matches your profile'), findsOneWidget);
    expect(buttonEnabled(tester, 'Save Payout Account'), isTrue);
  });

  testWidgets('an unresolvable account shows the failed state with Retry', (
    tester,
  ) async {
    await pump(tester);
    await pickGtBank(tester);
    await tester.enterText(find.byType(TextField), '0023456789');
    await tester.pumpAndSettle();

    expect(find.text('We couldn’t verify that account'), findsOneWidget);
    expect(find.widgetWithText(Button, 'Retry Verification'), findsOneWidget);
    expect(buttonEnabled(tester, 'Save Payout Account'), isFalse);
  });

  void expectOnlyUnavailable(WidgetTester tester) {
    expect(
      find.text('Payout details can’t be added to this account.'),
      findsOneWidget,
    );
    expect(find.text('Payout Account'), findsWidgets);
    expect(
      find.textContaining('Requests pay out to this account'),
      findsNothing,
    );
    expect(find.byType(AppSelectField), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.textContaining('Paystack'), findsNothing);
    expect(find.text('Checking with your bank…'), findsNothing);
    expect(find.text('Retry Verification'), findsNothing);
    expect(find.text('Save Payout Account'), findsNothing);
  }

  testWidgets('opened by its address, an account the API never pays sees '
      'only the unavailable sentence', (tester) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      const PayoutAccountScreen(),
      earningsRepository: _NeverPaidStatus(),
    );
    await tester.pumpAndSettle();

    expectOnlyUnavailable(tester);
  });

  testWidgets('a refused submit leaves only the unavailable sentence, with '
      'no inputs, Retry or Save', (tester) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      const PayoutAccountScreen(),
      earningsRepository: _NeverPaid(),
    );
    await tester.pumpAndSettle();
    await pickGtBank(tester);
    await tester.enterText(find.byType(TextField), '0123456789');
    await tester.pumpAndSettle();

    expectOnlyUnavailable(tester);
  });

  for (final variant in screenVariants) {
    testWidgets('draws the ${variant.name} frame', (tester) async {
      await pump(tester, variant: variant);
      final ios = variant.platform == TargetPlatform.iOS;
      expect(
        find.byIcon(ios ? AppIcons.chevronLeft : AppIcons.arrowBack),
        findsOneWidget,
      );
      expect(find.text('Payout Account'), findsOneWidget);
      expect(find.text('Bank'), findsOneWidget);
      expect(find.text('Account Number'), findsOneWidget);
      expectCleanFrame(tester);
    });
  }
}

/// The store review account's payout form: the API refuses every payout
/// detail (403 payouts_unavailable), which the repository maps to this.
class _NeverPaid extends EarningsRepositoryFake {
  _NeverPaid() : super(viewer: 'maisonadaora', resolveDelay: Duration.zero);

  @override
  Future<BankResolution> resolveBank(String bankCode, String accountNumber) =>
      Future<BankResolution>.error(
        const EarningsException(EarningsErrorCode.payoutsUnavailable),
      );
}

/// The store review account as `GET /me` reads it: designer, never paid.
class _NeverPaidStatus extends EarningsRepositoryFake {
  _NeverPaidStatus()
    : super(viewer: 'maisonadaora', resolveDelay: Duration.zero);

  @override
  Future<DesignerStatus> status() async => (await super.status()).copyWith(
    payoutAccount: null,
    payoutsAvailable: false,
  );
}
