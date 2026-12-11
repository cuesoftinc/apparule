import 'package:apparule/src/core/theme/tokens/type_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';
import '../../../helpers/state_suite.dart';

void main() {
  stateSuite(
    'AppHeaderAction',
    (onPressed) => AppHeaderAction(label: 'Help', onPressed: onPressed),
    () => find.text('Help'),
  );

  group('AppHeader inline', () {

    // A pane mid-transition on a wide iPad (Settings to Home) once gave the
    // header 140 px, and its two 80 px slots overflowed by 60.
    for (final platform in <AppPlatform>[
      AppPlatform.ios,
      AppPlatform.android,
    ]) {
    }

    testWidgets('no onBack hides the back button', (tester) async {
      await pumpComponent(
        tester,
        const AppHeader(title: 'Settings', platform: AppPlatform.ios),
      );
      expect(find.byIcon(AppIcons.chevronLeft), findsNothing);
    });

    testWidgets('the back button reports taps', (tester) async {
      var taps = 0;
      await pumpComponent(
        tester,
        AppHeader(
          title: 'Settings',
          onBack: () => taps++,
          backLabel: 'Back',
          platform: AppPlatform.ios,
        ),
      );
      await tester.tap(find.byIcon(AppIcons.chevronLeft));
      expect(taps, 1);
    });
  });

}

void _noop() {}
