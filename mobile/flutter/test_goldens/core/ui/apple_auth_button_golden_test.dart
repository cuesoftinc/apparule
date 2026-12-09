import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/core/ui/provider_auth_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_themes.dart';

/// AppleAuthButton — the Human Interface Guidelines white style (white fill,
/// black mark, title and outline in both themes), `state`
/// default/loading/disabled and pressed, both themes.
void main() {
  themedGoldenTest(
    'AppleAuthButton states',
    fileName: 'apple_auth_button',
    // The loading cell hosts a spinner — never settles.
    pumpBeforeTest: pumpFrame,
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <Widget>[
        GoldenTestScenario(
          name: 'default',
          child: SizedBox(
            width: 320,
            child: AppleAuthButton(
              label: 'Continue with Apple',
              onPressed: () {},
            ),
          ),
        ),
        GoldenTestScenario(
          name: 'loading',
          child: SizedBox(
            width: 320,
            child: AppleAuthButton(
              label: 'Continue with Apple',
              loading: true,
              onPressed: () {},
            ),
          ),
        ),
        GoldenTestScenario(
          name: 'disabled',
          child: const SizedBox(
            width: 320,
            child: AppleAuthButton(
              label: 'Continue with Apple',
              onPressed: null,
            ),
          ),
        ),
      ],
    ),
  );

  themedGoldenTest(
    'AppleAuthButton pressed',
    fileName: 'apple_auth_button_pressed',
    whilePerforming: press(find.byType(AppleAuthButton)),
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <Widget>[
        GoldenTestScenario(
          name: 'pressed',
          child: SizedBox(
            width: 320,
            child: AppleAuthButton(
              label: 'Continue with Apple',
              onPressed: () {},
            ),
          ),
        ),
      ],
    ),
  );
}
