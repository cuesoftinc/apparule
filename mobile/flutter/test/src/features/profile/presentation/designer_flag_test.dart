import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/presentation/profile_view_model.dart';
import 'package:apparule/src/features/profile/presentation/settings_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/in_memory_persistence.dart';
import '../../../../helpers/pump_app.dart';

/// An earnings repository whose designer status (it reads the payout
/// account) always fails.
class _PayoutDown extends EarningsRepositoryFake {
  _PayoutDown() : super(resolveDelay: Duration.zero);

  @override
  Future<DesignerStatus> status() async => throw StateError('payout down');
}

const SignedInViewer _designer = SignedInViewer(
  id: 'acct-temi',
  username: 'temi.adeyemi',
  displayName: 'Temitope Adeyemi',
  isDesigner: true,
  isAdult: true,
);

/// The designer flag is the signed-in account's own (`/me`), so a failed
/// payout-account read never hides a designer's Bio, designer rows or looks.
void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);

  testWidgets('Settings keeps the designer rows when the payout read fails', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.pumpApp(
      const SettingsScreen(),
      profileRepository: ProfileRepositoryFake(now: () => pinned),
      earningsRepository: _PayoutDown(),
      signedInViewer: _designer,
    );
    await tester.pumpAndSettle();
    expect(find.text('Designer profile active'), findsOneWidget);
    expect(find.text('Earnings & Payouts'), findsOneWidget);
    expect(find.text('Become a Designer'), findsNothing);
  });

  testWidgets('Edit Profile keeps the Bio field when the payout read fails', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      profileRepository: ProfileRepositoryFake(now: () => pinned),
      earningsRepository: _PayoutDown(),
      signedInViewer: _designer,
    );
    routerOf(tester).go(const EditProfileRoute().location);
    await tester.pumpAndSettle();
    expect(find.text('Bio'), findsOneWidget);
  });

  test('the own profile stays a designer one when payout fails', () async {
    final container = ProviderContainer(
      overrides: fakeRepositoryOverrides(
        persistenceService: InMemoryPersistenceService(),
        authRepository: AuthRepositoryFake(
          initialSession: AuthRepositoryFake.seedSession,
        ),
        profileRepository: ProfileRepositoryFake(now: () => pinned),
        earningsRepository: _PayoutDown(),
        signedInViewer: _designer,
      ),
    );
    addTearDown(container.dispose);
    final sub = container.listen(profileViewModelProvider.future, (_, _) {});
    addTearDown(sub.close);
    final state = await sub.read();
    expect(state, isNotNull);
    expect(state!.designerEnabled, isTrue);
  });
}
