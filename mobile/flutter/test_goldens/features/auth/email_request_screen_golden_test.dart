import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/features/auth/presentation/email_request_screen.dart';

import '../../helpers/golden_themes.dart';
import '../../helpers/screen_frame.dart';

/// Email Code Request (Figma iOS 68:645 and Android 69:691); both themes.
void main() {
  themedGoldenTest(
    'EmailRequestScreen',
    fileName: 'email_request_screen',
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'iOS',
          child: screenFrame(
            const EmailRequestScreen(platform: AppPlatform.ios),
          ),
        ),
        GoldenTestScenario(
          name: 'Android',
          child: screenFrame(
            const EmailRequestScreen(platform: AppPlatform.android),
          ),
        ),
      ],
    ),
  );
}
