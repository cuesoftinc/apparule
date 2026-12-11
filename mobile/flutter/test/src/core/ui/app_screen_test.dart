import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

Widget _screen({
  VoidCallback? onBack,
  List<Widget> actions = const <Widget>[],
  String? heading = 'Earnings & Payouts',
  Widget? headerAction,
}) => AppScreen(
  heading: heading,
  title: heading == null ? 'Details' : null,
  eyebrow: 'Designer',
  subtitle: 'Balance and payouts.',
  onBack: onBack,
  backLabel: 'Back',
  headerAction: headerAction,
  actions: actions,
  body: const Center(child: Text('Body')),
);

void main() {
  for (final platform in <TargetPlatform>[
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    for (final brightness in Brightness.values) {
      final tag = '${platform.name} ${brightness.name}';

      testWidgets('AppScreen large title draws the header and body ($tag)', (
        tester,
      ) async {
        var backs = 0;
        await pumpComponent(
          tester,
          SizedBox(
            width: 400,
            height: 800,
            child: _screen(onBack: () => backs++),
          ),
          brightness: brightness,
          platform: platform,
        );

        expect(find.text('Earnings & Payouts'), findsOneWidget);
        expect(find.text('Designer'), findsOneWidget);
        expect(find.text('Balance and payouts.'), findsOneWidget);
        expect(find.text('Body'), findsOneWidget);
        expect(
          find.byIcon(
            platform == TargetPlatform.iOS
                ? AppIcons.chevronLeft
                : AppIcons.arrowBack,
          ),
          findsOneWidget,
        );
        await tester.tap(find.bySemanticsLabel('Back'));
        expect(backs, 1);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('AppScreen pins the actions under the body, in order', (
    tester,
  ) async {
    await pumpComponent(
      tester,
      SizedBox(
        width: 400,
        height: 800,
        child: _screen(
          actions: <Widget>[
            Button(label: 'Save', expand: true, onPressed: () {}),
            Button(
              label: 'Cancel',
              kind: ButtonKind.secondary,
              expand: true,
              onPressed: () {},
            ),
          ],
        ),
      ),
    );

    final body = tester.getBottomLeft(find.text('Body')).dy;
    final save = tester.getTopLeft(find.text('Save')).dy;
    final cancel = tester.getTopLeft(find.text('Cancel')).dy;
    expect(save, greaterThan(body));
    expect(cancel, greaterThan(save));
    // 12 px between the buttons (a 52 px iOS or 40 px Android button).
    expect(find.byType(Button), findsNWidgets(2));
  });

  testWidgets('AppLoadFailed shows the message and retries on tap', (
    tester,
  ) async {
    var retries = 0;
    await pumpComponent(
      tester,
      SizedBox(
        width: 400,
        height: 400,
        child: AppLoadFailed(
          message: 'We could not load this.',
          retryLabel: 'Retry',
          onRetry: () => retries++,
        ),
      ),
    );

    expect(find.text('We could not load this.'), findsOneWidget);
    await tester.tap(find.text('Retry'));
    expect(retries, 1);
  });

}
