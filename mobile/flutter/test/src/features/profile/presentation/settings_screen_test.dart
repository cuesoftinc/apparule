import 'dart:async';

import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/theme_mode_controller.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/utils/height_unit.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/appearance_screen.dart';
import 'package:apparule/src/features/profile/presentation/help_support_screen.dart';
import 'package:apparule/src/features/profile/presentation/settings_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/notched.dart';
import '../../../../helpers/pump_app.dart';
import '../../../../helpers/pump_variant.dart';

/// B7 settings root (Figma 562:21420): flat icon rows under Account, App
/// and Designers, the designer rows off the earnings status, Log Out, and
/// the Appearance and Help and Support pages that hold the theme, language,
/// measurement set and legal links.
void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);

  Future<void> pump(
    WidgetTester tester, {
    Widget screen = const SettingsScreen(),
    EarningsRepositoryFake? earnings,
    ProfileRepositoryFake? profile,
  }) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.pumpApp(
      screen,
      profileRepository: profile ?? ProfileRepositoryFake(now: () => pinned),
      earningsRepository:
          earnings ??
          EarningsRepositoryFake(
            now: () => pinned,
            resolveDelay: Duration.zero,
          ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('draws the three sections as flat rows, as the frame', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('Settings'), findsOneWidget);
    for (final text in <String>[
      'Account',
      'Edit Profile',
      'Name, bio and photo',
      'Account and Data',
      'Download, connections and deletion',
      'Notifications',
      'Push and email alerts',
      'App',
      'Appearance',
      'System',
      'Body',
      'The body your 3D models show',
      'Height Unit',
      'Enter and show your height',
      'Help and Support',
      'Designers',
      // Non-designer → the become-a-designer row.
      'Become a Designer',
      'Sell made to measure looks',
      'Account Roles',
      'Organiser and model',
      'Log Out',
    ]) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    expect(find.byType(AppSectionHead), findsNWidgets(3));
    expect(find.byType(AppFlatRow), findsNWidgets(10));
    // Cards, the identity block and the legal footer are gone from the root.
    expect(find.text('Privacy and Consent'), findsNothing);
    expect(find.text('Terms of service'), findsNothing);
  });

  testWidgets('the Height Unit row switches between ft in and cm and '
      'remembers the pick', (tester) async {
    await pump(tester);

    final row = find.widgetWithText(AppFlatRow, 'Height Unit');
    expect(row, findsOneWidget);
    expect(
      tester.widget<AppFlatRow>(row).chevron,
      isFalse,
      reason: 'the switch takes the chevron place',
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(SettingsScreen)),
    );
    expect(container.read(heightUnitControllerProvider), HeightUnit.ftIn);

    await tester.tap(find.descendant(of: row, matching: find.text('cm')));
    await tester.pumpAndSettle();
    expect(container.read(heightUnitControllerProvider), HeightUnit.cm);
    expect(
      (await SharedPreferences.getInstance()).getString('height_unit'),
      'cm',
    );

    await tester.tap(find.descendant(of: row, matching: find.text('ft in')));
    await tester.pumpAndSettle();
    expect(container.read(heightUnitControllerProvider), HeightUnit.ftIn);
  });

  testWidgets('Log Out is a row with no chevron', (tester) async {
    await pump(tester);

    final logOut = tester.widget<AppFlatRow>(
      find.widgetWithText(AppFlatRow, 'Log Out'),
    );
    expect(logOut.chevron, isFalse);
    expect(logOut.onPressed, isNotNull);
  });

  testWidgets('a designer account shows the payout + earnings rows', (
    tester,
  ) async {
    await pump(
      tester,
      earnings: EarningsRepositoryFake(
        viewer: 'maisonadaora',
        now: () => pinned,
        resolveDelay: Duration.zero,
      ),
    );

    expect(find.text('Designer profile active'), findsOneWidget);
    expect(find.text('Payouts verified with Paystack'), findsOneWidget);
    expect(find.text('Earnings & Payouts'), findsOneWidget);
    expect(find.text('Become a Designer'), findsNothing);
  });

  testWidgets('a designer the API never pays gets a payout row that says so '
      'and opens nothing', (tester) async {
    await pump(
      tester,
      earnings: _NeverPaid(
        viewer: 'maisonadaora',
        now: () => pinned,
        resolveDelay: Duration.zero,
      ),
    );

    expect(find.text('Designer profile active'), findsOneWidget);
    expect(
      find.text('Payouts aren’t available on this account'),
      findsOneWidget,
    );
    expect(find.text('Finish verification to accept requests'), findsNothing);
    expect(find.text('Payouts verified with Paystack'), findsNothing);
    final row = tester.widget<AppFlatRow>(
      find.ancestor(
        of: find.text('Designer profile active'),
        matching: find.byType(AppFlatRow),
      ),
    );
    expect(row.onPressed, isNull);
    expect(row.chevron, isFalse);
    expect(find.text('Earnings & Payouts'), findsOneWidget);
  });

  testWidgets('deletion-pending surfaces the persistent warn banner', (
    tester,
  ) async {
    final profile = ProfileRepositoryFake(now: () => pinned);
    // Pre-pump arrangement loads seed assets — real async, so it must
    // run outside the FakeAsync test zone.
    await tester.runAsync(profile.requestDeletion);
    await pump(tester, profile: profile);

    expect(
      find.text(
        'Account deletion requested — your data will be removed '
        'after the 30-day grace period.',
      ),
      findsOneWidget,
    );
  });

  group('Settings in every variant', () {
    for (final variant in kScreenVariants) {
      testWidgets(variant.name, (tester) async {
        SharedPreferences.setMockInitialValues(<String, Object>{});
        await tester.pumpVariant(
          const SettingsScreen(),
          variant,
          profileRepository: ProfileRepositoryFake(now: () => pinned),
        );
        final colors = variant.mode == ThemeMode.dark
            ? AppColors.dark
            : AppColors.light;

        // The Settings frames sit on the Surface fill.
        expect(
          tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          colors.bgSurface,
        );
        expect(find.text('Account and Data'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  testWidgets('loading draws eight skeleton rows, no list', (tester) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.pumpApp(
      const SettingsScreen(),
      profileRepository: _PendingProfile(),
    );
    await tester.pump();

    expect(find.byType(AppFlatSkeleton), findsOneWidget);
    expect(find.byType(AppFlatRow), findsNothing);
  });

  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await pump(tester);
    await expectContentClearOfTopInsets(tester);
  });

  group('Appearance', () {
    testWidgets('the theme rows persist via PersistenceService', (
      tester,
    ) async {
      await pump(tester, screen: const AppearanceScreen());

      expect(find.text('Theme'), findsOneWidget);
      await tester.tap(find.text('Dark'));
      await tester.pumpAndSettle();

      final element = tester.element(find.byType(AppearanceScreen));
      final container = ProviderScope.containerOf(element);
      expect(container.read(themeModeControllerProvider), ThemeMode.dark);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('theme_mode'), 'dark');
    });

    testWidgets('language and the measurement set sit on the same page', (
      tester,
    ) async {
      final profile = ProfileRepositoryFake(now: () => pinned);
      await pump(tester, screen: const AppearanceScreen(), profile: profile);

      expect(find.text('Language'), findsOneWidget);
      expect(find.text('English'), findsOneWidget);
      expect(find.text('Measurement Set'), findsOneWidget);

      await tester.tap(find.text('Men'));
      await tester.pumpAndSettle();
      expect(
        (await profile.me())!.measurementTemplate,
        MeasurementTemplate.men,
      );
    });

    for (final (template, selected)
        in <(MeasurementTemplate?, MeasurementTemplate)>[
          (null, MeasurementTemplate.women),
          (MeasurementTemplate.women, MeasurementTemplate.women),
          (MeasurementTemplate.men, MeasurementTemplate.men),
        ]) {
      testWidgets('the measurement set of a ${template?.name} account reads '
          '${selected.name}', (tester) async {
        await pump(
          tester,
          screen: const AppearanceScreen(),
          profile: _TemplateProfile(template),
        );
        final women = tester.widget<AppFlatRow>(
          find.widgetWithText(AppFlatRow, 'Women'),
        );
        final men = tester.widget<AppFlatRow>(
          find.widgetWithText(AppFlatRow, 'Men'),
        );
        expect(women.selected, selected == MeasurementTemplate.women);
        expect(men.selected, selected == MeasurementTemplate.men);
      });
    }
  });

  testWidgets('Help and Support lists the guide, support and the legal pages', (
    tester,
  ) async {
    await pump(tester, screen: const HelpSupportScreen());

    for (final text in <String>[
      'Help',
      'How to Take Measurements',
      'Support',
      'Contact Support',
      'Email and phone',
      'Legal',
      'Terms of Service',
      'Privacy Policy',
    ]) {
      expect(find.text(text), findsWidgets, reason: text);
    }
    expect(find.byType(AppFlatRow), findsNWidgets(4));
  });
}

/// A profile that never answers, so the Loading state stays on screen.
class _PendingProfile extends ProfileRepositoryFake {
  @override
  Future<Profile?> me() => Completer<Profile?>().future;
}

/// The seeded profile with its measurement template replaced.
class _TemplateProfile extends ProfileRepositoryFake {
  _TemplateProfile(this.template);

  final MeasurementTemplate? template;

  @override
  Future<Profile?> me() async =>
      (await super.me())?.copyWith(measurementTemplate: template);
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
