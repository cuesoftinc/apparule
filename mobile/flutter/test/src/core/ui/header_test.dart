import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/pump_component.dart';
import '../../../helpers/state_suite.dart';

void main() {
  stateSuite(
    'AppHeaderAction',
    (onPressed) => AppHeaderAction(label: 'Help', onPressed: onPressed),
    () => find.text('Help'),
  );

  group('AppHeader inline', () {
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
