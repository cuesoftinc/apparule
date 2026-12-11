import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/presentation/body_choice_screen.dart';
import 'package:apparule/src/features/profile/presentation/body_settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/golden_themes.dart';
import '../../helpers/screen_frame.dart';

/// Which Body Should We Show You? (R118): nothing chosen, then Man chosen, on
/// iOS and Android; and Settings, Body with the Unisex body ticked; both
/// themes.
void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);
  // The theme controller hydrates through the persistence seam; goldens
  // run outside test/, so the analyzer can't see this is still a test.
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues(<String, Object>{});

  themedGoldenTest(
    'BodyChoiceScreen',
    fileName: 'body_choice_screen',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[
        for (final platform in AppPlatform.values)
          GoldenTestScenario(
            name: platform.isIos ? 'iOS' : 'Android',
            child: screenFrame(
              BodyChoiceScreen(platform: platform),
              authRepository: AuthRepositoryFake(
                initialSession: AuthRepositoryFake.seedSession,
              ),
            ),
          ),
      ],
    ),
  );

  themedGoldenTest(
    'BodyChoiceScreen chosen',
    fileName: 'body_choice_screen_chosen',
    pumpBeforeTest: settleThenPrecache,
    whilePerforming: (tester) async {
      await tester.tap(find.text('Man').first);
      await tester.pumpAndSettle();
      return null;
    },
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'Man (iOS)',
          child: screenFrame(
            const BodyChoiceScreen(platform: AppPlatform.ios),
            authRepository: AuthRepositoryFake(
              initialSession: AuthRepositoryFake.seedSession,
            ),
          ),
        ),
      ],
    ),
  );

  themedGoldenTest(
    'BodySettingsScreen',
    fileName: 'body_settings_screen',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'Settings, Body',
          child: screenFrame(
            const BodySettingsScreen(),
            profileRepository: ProfileRepositoryFake(now: () => pinned),
          ),
        ),
      ],
    ),
  );
}
