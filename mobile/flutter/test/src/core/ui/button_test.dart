import 'package:apparule/src/core/theme/tokens/type_tokens.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';

void main() {
  group('Button', () {
    testWidgets('the label follows the Figma Button text style per platform', (
      tester,
    ) async {
      TextStyle labelOf(AppPlatform platform) => tester
          .widget<Text>(
            find.descendant(
              of: find.byType(Button),
              matching: find.text('Next'),
            ),
          )
          .style!;

      for (final (platform, size, weight, line)
          in <(AppPlatform, double, FontWeight, double)>[
            (
              AppPlatform.android,
              AppTypeTokens.bodyStrong.fontSize!,
              AppTypeTokens.bodyStrong.fontWeight!,
              AppTypeTokens.bodyStrong.fontSize! *
                  AppTypeTokens.bodyStrong.height!,
            ),
            (
              AppPlatform.ios,
              AppTypeTokens.button.fontSize!,
              AppTypeTokens.button.fontWeight!,
              AppTypeTokens.button.fontSize! * AppTypeTokens.button.height!,
            ),
          ]) {
        await tester.pumpApp(
          Center(
            child: Button(label: 'Next', onPressed: () {}, platform: platform),
          ),
        );
        final style = labelOf(platform);
        expect(style.fontSize, size, reason: '$platform size');
        expect(style.fontWeight, weight, reason: '$platform weight');
        expect(style.height! * style.fontSize!, line, reason: '$platform line');
        expect(style.letterSpacing, 0, reason: '$platform letter spacing');
      }
    });

    testWidgets('tap fires onPressed', (tester) async {
      var taps = 0;
      await tester.pumpApp(
        Center(
          child: Button(label: 'Continue', onPressed: () => taps++),
        ),
      );

      await tester.tap(find.text('Continue'));
      await tester.pump(const Duration(milliseconds: 200));

      expect(taps, 1);
    });

    testWidgets('disabled (onPressed null) ignores taps', (tester) async {
      await tester.pumpApp(
        const Center(child: Button(label: 'Continue', onPressed: null)),
      );

      final semantics = tester.widget<Semantics>(
        find.descendant(
          of: find.byType(Button),
          matching: find.byWidgetPredicate(
            (widget) => widget is Semantics && widget.properties.button == true,
          ),
        ),
      );
      expect(semantics.properties.enabled, isFalse);

      await tester.tap(find.text('Continue'));
      await tester.pump(const Duration(milliseconds: 200));

      expect(tester.takeException(), isNull);
      expect(find.text('Continue'), findsOneWidget);
    });

    testWidgets('loading swaps the label for a spinner and blocks taps', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpApp(
        Center(
          child: Button(
            label: 'Continue',
            loading: true,
            onPressed: () => taps++,
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Continue'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      // The semantics label still announces the action (a11y).
      expect(find.bySemanticsLabel('Continue'), findsOneWidget);

      await tester.tap(find.byType(Button));
      await tester.pump(const Duration(milliseconds: 50));
      expect(taps, 0);
    });

    testWidgets('quiet-danger kind renders its label', (tester) async {
      await tester.pumpApp(
        Center(
          child: Button(
            label: 'Delete',
            kind: ButtonKind.quietDanger,
            onPressed: () {},
          ),
        ),
      );

      expect(find.text('Delete'), findsOneWidget);
    });
  });
}
