import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/resend_row.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';
import '../../../helpers/state_suite.dart';

void main() {
  stateSuite(
    'AppResendRow ready',
    (onPressed) => SizedBox(
      width: 353,
      child: AppResendRow(
        prompt: 'Didn’t get a code?',
        resendLabel: 'Resend Code',
        onResend: onPressed,
      ),
    ),
    () => find.text('Resend Code'),
  );

  group('AppResendRow', () {
    for (final brightness in Brightness.values) {
      testWidgets('Counting shows the muted countdown only '
          '(${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          const SizedBox(
            width: 353,
            child: AppResendRow(
              prompt: 'Didn’t get a code?',
              resendLabel: 'Resend Code',
              countdownLabel: 'Resend in 0:42',
              onResend: null,
            ),
          ),
          brightness: brightness,
        );
        expect(find.text('Resend in 0:42'), findsOneWidget);
        expect(find.text('Resend Code'), findsNothing);
        expect(
          tester.widget<Text>(find.text('Resend in 0:42')).style!.color,
          colors.textSecondary,
        );
      });

      testWidgets('Ready shows the accent button (${brightness.name})', (
        tester,
      ) async {
        final colors = colorsOf(brightness);
        var taps = 0;
        await pumpComponent(
          tester,
          SizedBox(
            width: 353,
            child: AppResendRow(
              prompt: 'Didn’t get a code?',
              resendLabel: 'Resend Code',
              onResend: () => taps++,
            ),
          ),
          brightness: brightness,
        );
        expect(
          tester.widget<Text>(find.text('Resend Code')).style!.color,
          colors.accentPressed,
        );
        await tester.tap(find.text('Resend Code'));
        expect(taps, 1);
      });
    }

    testWidgets('iOS is 52 px tall, Android 44 px', (tester) async {
      for (final (platform, height) in <(AppPlatform, double)>[
        (AppPlatform.ios, 52),
        (AppPlatform.android, 44),
      ]) {
        await pumpComponent(
          tester,
          SizedBox(
            width: 353,
            child: AppResendRow(
              prompt: 'Didn’t get a code?',
              resendLabel: 'Resend Code',
              onResend: () {},
              platform: platform,
            ),
          ),
        );
        expect(tester.getSize(find.byType(AppResendRow)).height, height);
      }
    });
  });
}
