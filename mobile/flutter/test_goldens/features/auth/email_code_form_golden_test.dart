import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/features/auth/presentation/email_code_form.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_themes.dart';
import '../../helpers/screen_frame.dart';

/// The emailed-code form on C1: the address step, then the six-digit code step
/// that follows a request (the fake repository answers it), both themes.
void main() {
  const formSize = Size(342, 230);

  themedGoldenTest(
    'EmailCodeForm address step',
    fileName: 'email_code_form_address',
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'address',
          child: screenFrame(
            const Material(child: EmailCodeForm()),
            size: formSize,
          ),
        ),
      ],
    ),
  );

  themedGoldenTest(
    'EmailCodeForm code step',
    fileName: 'email_code_form_code',
    whilePerforming: (tester) async {
      await tester.enterText(find.byType(TextField), 'grace@example.com');
      await tester.tap(find.text('Continue with Email'));
      await tester.pumpAndSettle();
      return null;
    },
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'code',
          child: screenFrame(
            const Material(child: EmailCodeForm()),
            size: formSize,
          ),
        ),
      ],
    ),
  );
}
