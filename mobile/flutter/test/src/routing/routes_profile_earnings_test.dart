import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/earnings/presentation/designer_onboarding_screen.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_screen.dart';
import 'package:apparule/src/features/earnings/presentation/payout_account_screen.dart';
import 'package:apparule/src/features/profile/presentation/account_data_screen.dart';
import 'package:apparule/src/features/profile/presentation/appearance_screen.dart';
import 'package:apparule/src/features/profile/presentation/edit_profile_screen.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_screen.dart';
import 'package:apparule/src/features/profile/presentation/help_support_screen.dart';
import 'package:apparule/src/features/profile/presentation/notification_settings_screen.dart';
import 'package:apparule/src/features/profile/presentation/privacy_settings_screen.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_screen.dart';
import 'package:apparule/src/features/profile/presentation/settings_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/boot_app.dart';
import '../../helpers/top_bar_action.dart';

/// The profile/earnings wave's routes: typed locations, deep-link
/// resolution (settings subs stack the root; C12 stacks the profile),
/// and the C13 onboarding → payout walk end-to-end over the fakes.
void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);

  AuthRepositoryFake signedIn() =>
      AuthRepositoryFake(initialSession: AuthRepositoryFake.seedSession);

  testWidgets('deep links resolve their screens over the seeded fakes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: signedIn(),
    );
    final router = routerOf(tester)
      // The literal /profile/edit segment must win over :username.
      ..go(const EditProfileRoute().location);
    await tester.pumpAndSettle();
    expect(find.byType(EditProfileScreen), findsOneWidget);
    expect(find.byType(PublicProfileScreen), findsNothing);

    router.go(const PublicProfileRoute(username: 'maisonadaora').location);
    await tester.pumpAndSettle();
    expect(find.byType(PublicProfileScreen), findsOneWidget);

    // A C12 deep link stacks the profile beneath the list.
    router.go(const FollowersRoute(username: 'maisonadaora').location);
    await tester.pumpAndSettle();
    expect(find.byType(FollowListScreen), findsOneWidget);

    // Settings subs are full-screen siblings of the Settings root.
    router.go(const NotificationSettingsRoute().location);
    await tester.pumpAndSettle();
    expect(find.byType(NotificationSettingsScreen), findsOneWidget);

    router.go(const PrivacySettingsRoute().location);
    await tester.pumpAndSettle();
    expect(find.byType(PrivacySettingsScreen), findsOneWidget);

    router.go(const AccountDataRoute().location);
    await tester.pumpAndSettle();
    expect(find.byType(AccountDataScreen), findsOneWidget);

    router.go(const AppearanceRoute().location);
    await tester.pumpAndSettle();
    expect(find.byType(AppearanceScreen), findsOneWidget);

    router.go(const HelpSupportRoute().location);
    await tester.pumpAndSettle();
    expect(find.byType(HelpSupportScreen), findsOneWidget);

    router.go(const SettingsRoute().location);
    await tester.pumpAndSettle();
    expect(find.byType(SettingsScreen), findsOneWidget);

    router.go(const EarningsRoute().location);
    await tester.pumpAndSettle();
    expect(find.byType(EarningsScreen), findsOneWidget);
  });

  testWidgets('C13 walks intro → payout → verified end-to-end over the '
      'fakes', (tester) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final earnings = EarningsRepositoryFake(
      now: () => pinned,
      resolveDelay: Duration.zero,
    );
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: signedIn(),
      earningsRepository: earnings,
    );
    routerOf(tester).go(const DesignerOnboardingRoute().location);
    await tester.pumpAndSettle();

    // Intro (canvas 204:1140): headline, bullets, prefilled form.
    expect(find.text('Brand Name'), findsOneWidget);
    expect(
      find.text(
        'Tell us about your brand. Your designer profile opens as soon as '
        'you create it.',
      ),
      findsOneWidget,
    );
    expect(find.widgetWithText(TextField, 'temi.adeyemi'), findsOneWidget);
    expect(
      find.text('Your page: apparule.cuesoft.io/temi.adeyemi'),
      findsOneWidget,
    );

    // The brand name starts empty and Create waits for the terms.
    expect(find.widgetWithText(TextField, 'Temitope Adeyemi'), findsNothing);
    await tester.enterText(find.byType(TextField).first, 'Temitope Adeyemi');
    await tester.pump();
    expect(
      tester
          .widget<Button>(
            find.widgetWithText(Button, 'Create Designer Profile'),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(find.text('I agree to the Designer terms'));
    await tester.pump();

    await tester.tap(find.text('Create Designer Profile'));
    await tester.pumpAndSettle();

    // B8: intro hands off to the banking form.
    expect(find.byType(PayoutAccountScreen), findsOneWidget);
    expect((await earnings.status()).enabled, isTrue);

    // Pick the bank from the option sheet.
    await tester.tap(find.text('Select your bank'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GTBank'));
    await tester.pumpAndSettle();

    // A resolvable number confirms the holder name (uppercased).
    await tester.enterText(find.byType(TextField), '0123454521');
    await tester.pumpAndSettle();
    expect(find.text('TEMITOPE ADEYEMI'), findsOneWidget);
    expect(find.text('Account name matches your profile'), findsOneWidget);

    await tester.tap(topBarAction('Save Payout Account'));
    await tester.pumpAndSettle();
    expect(find.text('Payout account saved'), findsOneWidget);
    expect((await earnings.status()).payoutAccount?.accountLast4, '4521');
  });

  testWidgets('the C13 failed state offers retry + the support link', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final earnings = EarningsRepositoryFake(
      now: () => pinned,
      resolveDelay: Duration.zero,
    );
    // Pre-pump arrangement loads seed assets — real async, so it must
    // run outside the FakeAsync test zone.
    await tester.runAsync(
      () => earnings.enableDesigner(
        username: 'temi.adeyemi',
        displayName: 'Temitope Adeyemi',
      ),
    );
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: signedIn(),
      earningsRepository: earnings,
    );
    routerOf(tester).go(const PayoutAccountRoute().location);
    await tester.pumpAndSettle();

    expect(find.byType(DesignerOnboardingScreen), findsNothing);
    await tester.tap(find.text('Select your bank'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Zenith Bank'));
    await tester.pumpAndSettle();

    // The deterministic 00-prefix mismatch script.
    await tester.enterText(find.byType(TextField), '0012345678');
    await tester.pumpAndSettle();

    expect(find.text('We couldn’t verify that account'), findsOneWidget);
    expect(
      find.text('Check the bank and account number, then try again.'),
      findsOneWidget,
    );
    expect(find.text('Retry Verification'), findsOneWidget);
    expect(
      find.text('Still stuck after a few tries? Contact support'),
      findsOneWidget,
    );
  });
}
