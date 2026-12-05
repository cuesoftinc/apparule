import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/provider_auth_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';
import '../../../helpers/state_suite.dart';

void main() {
  for (final provider in AppAuthProvider.values) {
    final apple = provider == AppAuthProvider.apple;
    stateSuite(
      'ProviderAuthButton ${provider.name}',
      (onPressed) => SizedBox(
        width: 353,
        child: ProviderAuthButton(
          label: 'Continue with ${apple ? 'Apple' : 'Google'}',
          provider: provider,
          onPressed: onPressed,
        ),
      ),
      () => find.text('Continue with ${apple ? 'Apple' : 'Google'}'),
      hoverLayer: (c) => (apple ? c.appleStateLayer : c.googleStateLayer)
          .withValues(alpha: apple ? 0.16 : 0.08),
      pressedLayer: (c) => (apple ? c.appleStateLayer : c.googleStateLayer)
          .withValues(alpha: apple ? 0.24 : 0.12),
    );
  }

  group('ProviderAuthButton', () {
    for (final brightness in Brightness.values) {
      testWidgets('Apple fill and title follow the apple variables '
          '(${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          ProviderAuthButton(
            label: 'Continue with Apple',
            provider: AppAuthProvider.apple,
            onPressed: () {},
          ),
          brightness: brightness,
        );
        expect(fillOf(colors.appleFill), findsOneWidget);
        expect(
          tester.widget<Text>(find.text('Continue with Apple')).style!.color,
          colors.appleText,
        );
      });

      testWidgets('Google is a stroked fill with a dark title '
          '(${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          ProviderAuthButton(
            label: 'Continue with Google',
            provider: AppAuthProvider.google,
            onPressed: () {},
          ),
          brightness: brightness,
        );
        expect(fillOf(colors.googleFill), findsOneWidget);
        expect(
          tester.widget<Text>(find.text('Continue with Google')).style!.color,
          colors.googleText,
        );
      });
    }

    testWidgets('iOS is 52 px with 12 px corners, Android 44 px pill', (
      tester,
    ) async {
      for (final (platform, height, radius) in <(AppPlatform, double, double)>[
        (AppPlatform.ios, 52, 12),
        (AppPlatform.android, 44, 100),
      ]) {
        await pumpComponent(
          tester,
          SizedBox(
            width: 353,
            child: ProviderAuthButton(
              label: 'Continue with Apple',
              provider: AppAuthProvider.apple,
              onPressed: () {},
              platform: platform,
            ),
          ),
        );
        expect(tester.getSize(find.byType(ProviderAuthButton)).height, height);
        final fill = tester
            .widgetList<DecoratedBox>(find.byType(DecoratedBox))
            .map((d) => d.decoration)
            .whereType<BoxDecoration>()
            .firstWhere((d) => d.color == colorsOf(Brightness.light).appleFill);
        expect(fill.borderRadius, BorderRadius.circular(radius));
      }
    });

    testWidgets('loading swaps the title for a spinner and blocks taps', (
      tester,
    ) async {
      var taps = 0;
      await pumpComponent(
        tester,
        ProviderAuthButton(
          label: 'Continue with Google',
          provider: AppAuthProvider.google,
          loading: true,
          onPressed: () => taps++,
        ),
      );
      expect(find.text('Continue with Google'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      await tester.tap(find.byType(ProviderAuthButton), warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 50));
      expect(taps, 0);
    });

    testWidgets('the Apple and Google convenience wrappers set the provider', (
      tester,
    ) async {
      await pumpComponent(
        tester,
        AppleAuthButton(label: 'Continue with Apple', onPressed: () {}),
      );
      expect(
        tester
            .widget<ProviderAuthButton>(find.byType(ProviderAuthButton))
            .provider,
        AppAuthProvider.apple,
      );
    });
  });
}
