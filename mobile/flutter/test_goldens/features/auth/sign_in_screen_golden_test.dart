import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/features/auth/presentation/sign_in_screen.dart';

import '../../helpers/golden_themes.dart';
import '../../helpers/screen_frame.dart';

/// Welcome (Figma iOS 68:586 and Android 69:632): wordmark, hero photo with
/// the Fit Read-out, promise, Apple and Google, "or", the one Email or phone
/// number field with its Continue button, and the legal links; both themes.
void main() {
  themedGoldenTest(
    'SignInScreen',
    fileName: 'sign_in_screen',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'iOS',
          child: screenFrame(const SignInScreen(platform: AppPlatform.ios)),
        ),
        GoldenTestScenario(
          name: 'Android',
          child: screenFrame(const SignInScreen(platform: AppPlatform.android)),
        ),
      ],
    ),
  );
}
