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
    testWidgets('iOS centres the title between back and the action', (
      tester,
    ) async {
      await pumpComponent(
        tester,
        AppHeader(
          title: 'Settings',
          onBack: () {},
          backLabel: 'Back',
          trailing: const AppHeaderAction(label: 'Help', onPressed: _noop),
          platform: AppPlatform.ios,
        ),
        size: const Size(393, 852),
        alignment: Alignment.topCenter,
      );
      expect(find.byIcon(AppIcons.chevronLeft), findsOneWidget);
      expect(find.byIcon(AppIcons.arrowBack), findsNothing);
      expect(
        tester.getCenter(find.text('Settings')).dx,
        moreOrLessEquals(393 / 2, epsilon: 1),
      );
    });

    // A pane mid-transition on a wide iPad (Settings to Home) once gave the
    // header 140 px, and its two 80 px slots overflowed by 60.
    for (final platform in <AppPlatform>[
      AppPlatform.ios,
      AppPlatform.android,
    ]) {
      testWidgets('${platform.name}: a pane narrower than the two slots does '
          'not overflow', (tester) async {
        await pumpComponent(
          tester,
          SizedBox(
            width: 140,
            child: AppHeader(
              title: 'Blocked Accounts',
              onBack: () {},
              backLabel: 'Back',
              trailing: const AppHeaderAction(label: 'Help', onPressed: _noop),
              platform: platform,
            ),
          ),
          size: const Size(393, 852),
          alignment: Alignment.topLeft,
        );
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('Android draws the arrow back and a centred title', (
      tester,
    ) async {
      await pumpComponent(
        tester,
        AppHeader(
          title: 'Settings',
          onBack: () {},
          backLabel: 'Back',
          platform: AppPlatform.android,
        ),
        size: const Size(412, 915),
        alignment: Alignment.topCenter,
      );
      expect(find.byIcon(AppIcons.arrowBack), findsOneWidget);
      expect(find.byIcon(AppIcons.chevronLeft), findsNothing);
      expect(
        tester.getCenter(find.text('Settings')).dx,
        moreOrLessEquals(412 / 2, epsilon: 1),
      );
    });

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

  group('AppHeader large title call shape', () {
    for (final brightness in Brightness.values) {
      testWidgets('heading is the bar title, the lead is secondary text '
          '(${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          const AppHeader(
            style: AppHeaderStyle.largeTitle,
            eyebrow: 'Your Body',
            heading: 'Measurements',
            subtitle: 'Review each figure.',
            platform: AppPlatform.ios,
          ),
          brightness: brightness,
        );
        expect(
          tester.widget<Text>(find.text('Your Body')).style!.color,
          colors.textSecondary,
        );
        expect(
          tester.widget<Text>(find.text('Measurements')).style!.color,
          colors.textPrimary,
        );
        expect(
          tester.widget<Text>(find.text('Review each figure.')).style!.color,
          colors.textSecondary,
        );
      });
    }
  });

  group('AppHeaderAction', () {
    testWidgets('iOS uses the Button style, Android Body Strong', (
      tester,
    ) async {
      await pumpComponent(
        tester,
        const AppHeaderAction(
          label: 'Help',
          onPressed: _noop,
          platform: AppPlatform.ios,
        ),
      );
      expect(
        tester.widget<Text>(find.text('Help')).style!.fontSize,
        AppTypeTokens.button.fontSize,
      );
      await pumpComponent(
        tester,
        const AppHeaderAction(
          label: 'Help',
          onPressed: _noop,
          platform: AppPlatform.android,
        ),
      );
      expect(
        tester.widget<Text>(find.text('Help')).style!.fontSize,
        AppTypeTokens.bodyStrong.fontSize,
      );
    });
  });
}

void _noop() {}
