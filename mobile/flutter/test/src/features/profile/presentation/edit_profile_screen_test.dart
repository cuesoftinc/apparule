import 'package:apparule/src/core/data/height_unit_controller.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/edit_profile_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/notched.dart';
import '../../../../helpers/pump_variant.dart';

/// C9 edit profile (canvas 532:2): hydrates from the account, persists
/// display fields + the optional location, pops back to the profile
/// tab. Bio is designer-scoped, as on web.
void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);

  Future<ProfileRepositoryFake> bootToEdit(
    WidgetTester tester, {
    EarningsRepositoryFake? earningsRepository,
  }) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final repository = ProfileRepositoryFake(now: () => pinned);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      profileRepository: repository,
      earningsRepository: earningsRepository,
    );
    routerOf(tester).go(const EditProfileRoute().location);
    await tester.pumpAndSettle();
    return repository;
  }

  testWidgets('hydrates the form and persists edits through the '
      'repository — no bio field for the non-designer viewer', (tester) async {
    final repository = await bootToEdit(tester);

    expect(find.byType(EditProfileScreen), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Temitope Adeyemi'), findsOneWidget);
    // Bio is designer-only (web parity: no account-level bio edit) —
    // temi is the seeded non-designer.
    expect(find.text('Bio'), findsNothing);
    expect(find.widgetWithText(TextField, 'Lagos'), findsNWidgets(2));
    expect(
      find.text('Optional — used to recommend nearby designers.'),
      findsOneWidget,
    );

    await tester.enterText(
      find.widgetWithText(TextField, 'Temitope Adeyemi'),
      'Temitope A.',
    );
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();

    final me = await repository.me();
    expect(me!.displayName, 'Temitope A.');
    expect(me.location?.city, 'Lagos');
    // The hidden bio saves back unchanged.
    expect(
      me.bio,
      'Lagos girl who lives in ankara and lace. '
      'Saving looks for owambe season.',
    );
  });

  testWidgets('a designer session gets the bio field and persists it', (
    tester,
  ) async {
    final repository = await bootToEdit(
      tester,
      earningsRepository: EarningsRepositoryFake(viewer: 'maisonadaora'),
    );

    expect(find.text('Bio'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(
        TextField,
        'Lagos girl who lives in ankara and lace. '
        'Saving looks for owambe season.',
      ),
      'bridal & occasion wear',
    );
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();

    final me = await repository.me();
    expect(me!.bio, 'bridal & occasion wear');
  });

  Future<ProfileRepositoryFake> bootWith(
    WidgetTester tester,
    Future<void> Function(ProfileRepositoryFake) seed, {
    String? region,
  }) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final repository = ProfileRepositoryFake(now: () => pinned);
    await seed(repository);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      profileRepository: repository,
      overrides: <Override>[deviceRegionProvider.overrideWithValue(region)],
    );
    routerOf(tester).go(const EditProfileRoute().location);
    await tester.pumpAndSettle();
    return repository;
  }

  testWidgets('a saved location keeps its country when the city changes', (
    tester,
  ) async {
    final repository = await bootWith(
      tester,
      (r) => r.updateMe(
        location: const ProfileLocation(
          city: 'London',
          state: 'England',
          country: 'GB',
        ),
      ),
      region: 'NG',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'London'),
      'Manchester',
    );
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();

    final me = await repository.me();
    expect(me!.location?.city, 'Manchester');
    expect(me.location?.country, 'GB');
  });

  testWidgets('a first location takes the phone region, never a fixed one', (
    tester,
  ) async {
    final repository = await bootWith(
      tester,
      (r) => r.updateMe(clearLocation: true),
      region: 'CA',
    );
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(1), 'Toronto');
    await tester.enterText(fields.at(2), 'Ontario');
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();

    final me = await repository.me();
    expect(me!.location?.city, 'Toronto');
    expect(me.location?.country, 'CA');
  });

  testWidgets('keeps content clear of notch and status-bar top insets', (
    tester,
  ) async {
    applyNotchedView(tester);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      profileRepository: ProfileRepositoryFake(now: () => pinned),
    );
    routerOf(tester).go(const EditProfileRoute().location);
    await tester.pumpAndSettle();
    await expectContentClearOfTopInsets(tester);
  });

  group('Edit profile in every variant', () {
    for (final variant in kScreenVariants) {
      testWidgets(variant.name, (tester) async {
        await tester.pumpVariant(
          reducedMotion: true,
          const EditProfileScreen(),
          variant,
          profileRepository: ProfileRepositoryFake(now: () => pinned),
        );
        final colors = variant.mode == ThemeMode.dark
            ? AppColors.dark
            : AppColors.light;

        expect(
          tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
          colors.bgGround,
        );
        expect(find.text('Display Name'), findsOneWidget);
        expect(find.text('Save Changes'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });
}
