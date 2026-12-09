import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/features/auth/presentation/age_consent_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/golden_themes.dart';
import '../../helpers/screen_frame.dart';

/// Age and Parent Consent (Figma iOS 68:810 and Android 69:853): nothing
/// chosen, then 13 to 17 with the parent fields; both themes.
void main() {
  themedGoldenTest(
    'AgeConsentScreen',
    fileName: 'age_consent_screen',
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'iOS',
          child: screenFrame(
            const AgeConsentScreen(platform: AppPlatform.ios),
          ),
        ),
        GoldenTestScenario(
          name: 'Android',
          child: screenFrame(
            const AgeConsentScreen(platform: AppPlatform.android),
          ),
        ),
      ],
    ),
  );

  themedGoldenTest(
    'AgeConsentScreen teen',
    fileName: 'age_consent_screen_teen',
    whilePerforming: (tester) async {
      await tester.tap(find.text('I am 13 to 17').first);
      await tester.pumpAndSettle();
      return null;
    },
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: '13 to 17 (Android)',
          child: screenFrame(
            const AgeConsentScreen(platform: AppPlatform.android),
          ),
        ),
      ],
    ),
  );
}
