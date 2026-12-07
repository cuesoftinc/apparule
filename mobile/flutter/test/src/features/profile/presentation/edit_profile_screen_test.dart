import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/presentation/edit_profile_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/button_state.dart';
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

  testWidgets("the account's own country is kept, shown by name, and a new "
      'pick is saved; none is ever assumed', (tester) async {
    final repository = await bootToEdit(tester);
    expect(find.text('Country'), findsOneWidget);
    expect(find.text('Nigeria'), findsOneWidget);

    await tester.tap(find.text('Nigeria'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ghana').last);
    await tester.pumpAndSettle();
    expect(find.text('Ghana'), findsOneWidget);
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();

    final me = await repository.me();
    expect(me!.location?.country, 'GH');
    expect(me.location?.city, 'Lagos');
  });

  testWidgets('a city with no country waits for one before Save, then saves '
      'the pick', (tester) async {
    final repository = await bootToEdit(tester);
    await repository.updateMe(clearLocation: true);
    routerOf(tester).go(const ProfileRoute().location);
    await tester.pumpAndSettle();
    routerOf(tester).go(const EditProfileRoute().location);
    await tester.pumpAndSettle();
    expect(find.text('Select your country'), findsOneWidget);

    // Display name, City, State: the non-designer has no bio field.
    await tester.enterText(find.byType(TextField).at(1), 'Accra');
    await tester.pumpAndSettle();
    expect(buttonEnabled(tester, 'Save Changes'), isFalse);

    await tester.tap(find.text('Select your country'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ghana').last);
    await tester.pumpAndSettle();
    expect(buttonEnabled(tester, 'Save Changes'), isTrue);
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();

    final me = await repository.me();
    expect(me!.location?.country, 'GH');
    expect(me.location?.city, 'Accra');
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
