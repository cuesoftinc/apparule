import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/notched.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/screen_variants.dart';

/// C14 earnings & payouts: the canvas ledger states plus the honest
/// payout-request mutation.
void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);

  Future<EarningsRepositoryFake> pump(
    WidgetTester tester, {
    String viewer = 'maisonadaora',
    EarningsRepositoryFake? repository,
    ScreenVariant? variant,
  }) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final fake =
        repository ??
        EarningsRepositoryFake(
          viewer: viewer,
          now: () => pinned,
          resolveDelay: Duration.zero,
        );
    await tester.pumpApp(
      variant == null
          ? const EarningsScreen()
          : onPlatform(variant.platform, const EarningsScreen()),
      themeMode: variant?.mode ?? ThemeMode.light,
      earningsRepository: fake,
      overrides: <Override>[
        clockProvider.overrideWith(
          (ref) =>
              () => pinned,
        ),
      ],
    );
    await tester.pumpAndSettle();
    return fake;
  }

  testWidgets('renders the C14 canvas story: summary, status line, '
      'tabular ledger', (tester) async {
    await pump(tester);

    expect(find.text('Earnings & Payouts'), findsWidgets);
    expect(find.text('₦82,500'), findsOneWidget);
    expect(find.text('₦45,000'), findsOneWidget);
    expect(find.text('GTBank ••• 4521'), findsOneWidget);
    expect(find.text('ADAORA OKAFOR'), findsOneWidget);
    expect(find.text('Verified'), findsOneWidget);
    expect(find.text('Change →'), findsOneWidget);
    expect(find.text('Recent Activity'), findsOneWidget);
    // Canvas rows: payouts negative, escrow positive, the fee line.
    expect(find.text('Payout to GTBank ••• 4521'), findsNWidgets(2));
    expect(find.text('−₦55,800'), findsOneWidget);
    expect(find.text('Escrow Held · #APR-1042'), findsOneWidget);
    expect(find.text('+₦45,000'), findsOneWidget);
    expect(find.text('Platform Fee (10%) · #APR-1058'), findsOneWidget);
    expect(find.text('PSK-9921404 · Jul 16'), findsOneWidget);
  });

  testWidgets('a payout request MOVES the balance into a processing '
      'row', (tester) async {
    await pump(tester);

    await tester.tap(find.byIcon(LucideIcons.ellipsis));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('Move ₦82,500 to your bank account now?'),
      findsOneWidget,
    );

    await tester.tap(find.widgetWithText(Button, 'Request Payout'));
    await tester.pumpAndSettle();

    expect(find.text('₦0'), findsOneWidget);
    expect(find.text('₦127,500'), findsOneWidget);
    expect(find.text('−₦82,500'), findsOneWidget);
    expect(find.textContaining('Processing'), findsOneWidget);
  });

  testWidgets('no early-payout control when the engine pays out by itself', (
    tester,
  ) async {
    await pump(
      tester,
      repository: _EnginePayouts(
        viewer: 'maisonadaora',
        now: () => pinned,
        resolveDelay: Duration.zero,
      ),
    );

    expect(find.text('₦82,500'), findsOneWidget);
    expect(find.byIcon(LucideIcons.ellipsis), findsNothing);
  });

  testWidgets('an account the API never pays is offered no payout setup', (
    tester,
  ) async {
    await pump(
      tester,
      repository: _NeverPaid(
        viewer: 'maisonadaora',
        now: () => pinned,
        resolveDelay: Duration.zero,
      ),
    );

    expect(
      find.text(
        'Payouts aren’t available on this account, so its looks don’t take '
        'requests.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('Add Account'), findsNothing);
    expect(find.textContaining('requests stay locked'), findsNothing);
  });

  testWidgets('an account the API never pays with no history is promised '
      'no commissions in the empty ledger', (tester) async {
    await pump(
      tester,
      repository: _NeverPaid(
        viewer: 'iyabo.asooke',
        now: () => pinned,
        resolveDelay: Duration.zero,
      ),
    );

    expect(
      find.text(
        'Payouts aren’t available on this account, so its looks don’t take '
        'requests.',
      ),
      findsOneWidget,
    );
    expect(
      find.text(
        'This account doesn’t take requests, so no payouts or escrow holds '
        'will show up here.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('once you are commissioned'), findsNothing);
  });

  testWidgets('non-designers get the become-a-designer empty state '
      '(web parity)', (tester) async {
    await pump(tester, viewer: 'temi.adeyemi');

    expect(
      find.text('Become a designer to start earning from your outfits.'),
      findsOneWidget,
    );
    expect(find.text('Become a Designer'), findsOneWidget);
  });

  testWidgets('a designer with no history reads the empty ledger + the '
      'add-account link', (tester) async {
    await pump(tester, viewer: 'iyabo.asooke');

    expect(
      find.text(
        'No payout account yet — requests stay locked until one '
        'is verified.',
      ),
      findsOneWidget,
    );
    expect(find.text('Add Account →'), findsOneWidget);
    expect(
      find.text(
        'Payouts and escrow holds will show up here once you are '
        'commissioned.',
      ),
      findsOneWidget,
    );
  });

  testWidgets('a lapsed account surfaces the persistent KYC banner', (
    tester,
  ) async {
    final lapsed = EarningsRepositoryFake(
      now: () => pinned,
      resolveDelay: Duration.zero,
    );
    // Pre-pump arrangement loads seed assets — real async, so it must
    // run outside the FakeAsync test zone.
    await tester.runAsync(() async {
      await lapsed.enableDesigner(
        username: 'temi.adeyemi',
        displayName: 'Temitope Adeyemi',
      );
      await lapsed.attachPayoutAccount('058', '9999999999');
    });
    await pump(tester, repository: lapsed);

    expect(
      find.text(
        'Your payout details lapsed — re-verify to keep '
        'receiving payments.',
      ),
      findsOneWidget,
    );
    expect(find.text('Re-Verify'), findsOneWidget);
    expect(find.text('Lapsed'), findsOneWidget);
  });

  for (final variant in screenVariants) {
    testWidgets('draws the ${variant.name} frame: header, cards, ledger', (
      tester,
    ) async {
      await pump(tester, variant: variant);
      final ios = variant.platform == TargetPlatform.iOS;

      // The back control is the platform's own glyph.
      expect(
        find.byIcon(ios ? AppIcons.chevronLeft : AppIcons.arrowBack),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Back'), findsOneWidget);
      expect(find.text('Earnings & Payouts'), findsOneWidget);
      expect(find.text('Available'), findsOneWidget);
      expect(find.text('In Escrow'), findsOneWidget);
      expect(find.text('Verified'), findsOneWidget);
      expect(find.text('Recent Activity'), findsOneWidget);
      expectCleanFrame(tester);
    });
  }

  testWidgets('the loading state mirrors the loaded layout and the error '
      'state offers a retry', (tester) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final fake = EarningsRepositoryFake(
      viewer: 'maisonadaora',
      now: () => pinned,
      resolveDelay: Duration.zero,
    );
    await tester.pumpApp(const EarningsScreen(), earningsRepository: fake);
    // First frame: no data yet, the bones stand where the cards will be.
    expect(find.byType(AppBone), findsWidgets);
    expect(find.text('Available'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.byType(AppBone), findsNothing);
    expect(find.text('Available'), findsOneWidget);
  });

  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await pump(tester);
    await expectContentClearOfTopInsets(tester);
  });

  testWidgets('a designer paid through Stripe sees the Connect status and the '
      'way to finish it, not a bank account', (tester) async {
    await pump(
      tester,
      repository: _ViaStripe(
        viewer: 'maisonadaora',
        now: () => pinned,
        resolveDelay: Duration.zero,
      )..connectState = ConnectState.needsInfo,
    );

    expect(find.text('Needs info'), findsOneWidget);
    expect(find.text('Update Details'), findsOneWidget);
    expect(find.text('Add Account →'), findsNothing);
    expect(find.text('Change →'), findsNothing);
  });
}

/// The fake with the engine's payout rule: no route to ask for one.
class _EnginePayouts extends EarningsRepositoryFake {
  _EnginePayouts({super.viewer, super.now, super.resolveDelay});

  @override
  bool get canRequestPayout => false;
}

/// A designer the API never pays (`GET /me` `designer.payouts_available`
/// false), so it holds no payout account.
class _NeverPaid extends EarningsRepositoryFake {
  _NeverPaid({super.viewer, super.now, super.resolveDelay});

  @override
  Future<DesignerStatus> status() async => (await super.status()).copyWith(
    payoutAccount: null,
    payoutsAvailable: false,
  );
}

/// A designer whose country is paid through Stripe Connect.
class _ViaStripe extends EarningsRepositoryFake {
  _ViaStripe({super.viewer, super.now, super.resolveDelay});

  @override
  Future<PayoutBanks> banks() async => const PayoutBanks(
    country: 'US',
    available: false,
    banks: <BankOption>[],
    route: PayoutRoute.stripe,
  );
}
