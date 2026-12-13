import 'package:apparule/src/core/ui/app_select.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/top_bar_action.dart';

/// Payouts follow the profile's own country, as the server reads it.
class _ByProfile extends EarningsRepositoryFake {
  _ByProfile(this.profiles) : super(resolveDelay: Duration.zero);

  final ProfileRepositoryFake profiles;
  int reads = 0;

  @override
  Future<PayoutBanks> banks() async {
    reads++;
    final code = (await profiles.me())?.location?.country ?? '';
    final country = code.isEmpty ? null : code;
    return PayoutBanks(
      country: country,
      available: country == 'NG',
      banks: country == 'NG'
          ? EarningsRepositoryFake.bankOptions
          : const <BankOption>[],
    );
  }
}

void main() {
  testWidgets('adding the country from the payout screen brings the bank '
      'form back when Edit Profile saves', (tester) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final profiles = ProfileRepositoryFake(
      now: () => DateTime.utc(2026, 7, 22, 12),
    );
    final earnings = _ByProfile(profiles);
    await tester.runAsync(() async {
      await profiles.updateMe(clearLocation: true);
      await earnings.enableDesigner(
        username: 'temi.adeyemi',
        displayName: 'Temitope Adeyemi',
      );
    });
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      profileRepository: profiles,
      earningsRepository: earnings,
    );
    routerOf(tester).go(const PayoutAccountRoute().location);
    await tester.pumpAndSettle();
    expect(find.text('Add your country to set up payouts'), findsOneWidget);
    expect(find.byType(AppSelectField), findsNothing);
    final before = earnings.reads;

    await tester.tap(find.text('Edit Profile'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select your country'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nigeria').last);
    await tester.pumpAndSettle();
    await tester.tap(topBarAction('Save Changes'));
    await tester.pumpAndSettle();

    expect(find.text('Add your country to set up payouts'), findsNothing);
    expect(find.text('Select your bank'), findsOneWidget);
    expect(earnings.reads, greaterThan(before));
  });
}
