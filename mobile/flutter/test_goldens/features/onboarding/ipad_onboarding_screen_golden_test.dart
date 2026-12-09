import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/features/onboarding/presentation/onboarding_screen.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_themes.dart';
import '../../helpers/screen_frame.dart';

/// The first onboarding page on the iPad (C84): the Runway Walk across the
/// top with the copy and the controls under it in portrait, down the left
/// with the copy and the controls beside it in landscape; both themes.
void main() {
  GoldenTestScenario scenario(String label, Size size) => GoldenTestScenario(
    name: label,
    child: screenFrame(
      const OnboardingScreen(platform: AppPlatform.ios),
      size: size,
    ),
  );
  themedGoldenTest(
    'OnboardingScreen iPad',
    fileName: 'ipad_onboarding_screen',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[
        scenario('iPad portrait', const Size(744, 1133)),
        scenario('iPad landscape', const Size(1133, 744)),
      ],
    ),
  );
}
