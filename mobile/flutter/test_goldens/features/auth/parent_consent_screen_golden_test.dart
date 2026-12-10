import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/features/auth/presentation/parent_consent_screen.dart';

import '../../helpers/golden_themes.dart';
import '../../helpers/screen_frame.dart';

/// Parent Approval for a 13 to 17 account: the held screen a teen reaches
/// before a parent has approved, and the same screen reached from Settings;
/// both themes.
void main() {
  themedGoldenTest(
    'ParentConsentScreen',
    fileName: 'parent_consent_screen',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'held',
          child: screenFrame(const ParentConsentScreen(held: true)),
        ),
        GoldenTestScenario(
          name: 'from Settings',
          child: screenFrame(const ParentConsentScreen()),
        ),
      ],
    ),
  );
}
