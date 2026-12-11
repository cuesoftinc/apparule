import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/earnings/presentation/designer_onboarding_screen.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_screen.dart';
import 'package:apparule/src/features/earnings/presentation/payout_account_screen.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/measurements/presentation/vault_screen.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/presentation/delete_account_screen.dart';
import 'package:apparule/src/features/profile/presentation/edit_profile_screen.dart';
import 'package:apparule/src/features/profile/presentation/settings_screen.dart';
import 'package:apparule/src/features/profile/presentation/settings_split.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/adaptive_golden.dart';
import '../../helpers/golden_themes.dart';
import '../../helpers/screen_frame.dart';

/// One You page on the iPad (C84): the whole window in portrait and in
/// landscape (Settings beside its page, the forms beside their picture, the
/// earnings in two columns, the vault with its 3D body, Delete Account plain
/// on the margins, Appearance's choices side by side); both themes.
void _ipadGolden(
  String name,
  String fileName,
  Widget screen, {
  required String viewer,
}) {
  final measurements = MeasurementRepositoryFake(
    now: () => DateTime.utc(2026, 7, 22, 12),
  );
  final pinned = DateTime.utc(2026, 7, 22, 12);
  GoldenTestScenario scenario(String label, Size size) => GoldenTestScenario(
    name: label,
    child: screenFrame(
      screen,
      size: size,
      path: '/settings',
      profileRepository: ProfileRepositoryFake(now: () => pinned),
      measurementRepository: measurements,
      earningsRepository: EarningsRepositoryFake(
        viewer: viewer,
        now: () => pinned,
        resolveDelay: Duration.zero,
      ),
      overrides: <Override>[
        clockProvider.overrideWith(
          (ref) =>
              () => pinned,
        ),
      ],
    ),
  );
  themedGoldenTest(
    name,
    fileName: fileName,
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[...adaptiveScenarios(scenario)],
    ),
  );
}

void main() {
  // The theme controller hydrates through the persistence seam; goldens
  // run outside test/, so the analyzer can't see this is still a test.
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues(<String, Object>{});

  _ipadGolden(
    'SettingsScreen iPad',
    'ipad_settings_screen',
    const SettingsScreen(),
    viewer: 'temi.adeyemi',
  );
  _ipadGolden(
    'EditProfileScreen iPad',
    'ipad_edit_profile_screen',
    const EditProfileScreen(),
    viewer: 'temi.adeyemi',
  );
  _ipadGolden(
    'EarningsScreen iPad',
    'ipad_earnings_screen',
    const EarningsScreen(),
    viewer: 'maisonadaora',
  );
  _ipadGolden(
    'DesignerOnboardingScreen iPad',
    'ipad_designer_onboarding_screen',
    const DesignerOnboardingScreen(),
    viewer: 'temi.adeyemi',
  );
  _ipadGolden(
    'PayoutAccountScreen iPad',
    'ipad_payout_account_screen',
    const PayoutAccountScreen(),
    viewer: 'maisonadaora',
  );
  _ipadGolden(
    'VaultScreen iPad',
    'ipad_vault_screen',
    const VaultScreen(),
    viewer: 'temi.adeyemi',
  );
  _ipadGolden(
    'DeleteAccountScreen iPad',
    'ipad_delete_account_screen',
    const DeleteAccountScreen(),
    viewer: 'temi.adeyemi',
  );
  _ipadGolden(
    'AppearanceScreen iPad',
    'ipad_appearance_screen',
    const SettingsEntry(page: SettingsPage.appearance),
    viewer: 'temi.adeyemi',
  );
  _ipadGolden(
    'BodySettingsScreen iPad',
    'ipad_body_settings_screen',
    const SettingsEntry(page: SettingsPage.body),
    viewer: 'temi.adeyemi',
  );
}
