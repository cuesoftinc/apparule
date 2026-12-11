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

  testWidgets('home: the logo at the left, every action at the right', (
    tester,
  ) async {
    await pumpComponent(
      tester,
      const SizedBox(
        width: 390,
        child: AppHeader(
          style: AppHeaderStyle.home,
          leading: Icon(AppIcons.plus, key: Key('plus')),
          center: SizedBox(key: Key('logo'), width: 80, height: 24),
          trailing: Icon(AppIcons.heart, key: Key('bell')),
        ),
      ),
      size: const Size(390, 800),
      alignment: Alignment.topCenter,
    );
    final logo = tester.getRect(find.byKey(const Key('logo')));
    final plus = tester.getRect(find.byKey(const Key('plus')));
    final bell = tester.getRect(find.byKey(const Key('bell')));
    expect(logo.left, lessThan(20));
    expect(plus.left, greaterThanOrEqualTo(logo.right));
    expect(bell.left, greaterThanOrEqualTo(plus.right));
    expect(bell.right, greaterThan(390 - 20));
    expect(logo.left, lessThan(plus.left));
  });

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
