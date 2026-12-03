import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/features/auth/presentation/sign_in_screen.dart';

import '../../helpers/golden_themes.dart';
import '../../helpers/screen_frame.dart';

/// C1 — the auth screen (canvas 167:13): gradient wordmark + tagline, Google,
/// Apple (iOS and web only), the emailed code and legal links; both themes.
void main() {
  themedGoldenTest(
    'SignInScreen',
    fileName: 'sign_in_screen',
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'Google + email (Android)',
          child: screenFrame(const SignInScreen()),
        ),
        GoldenTestScenario(
          name: 'Google + Apple + email (iOS, web)',
          child: screenFrame(const SignInScreen(showApple: true)),
        ),
      ],
    ),
  );
}
