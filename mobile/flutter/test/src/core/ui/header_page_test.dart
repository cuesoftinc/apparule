import 'package:apparule/src/core/ui/header_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

/// Figma draws no fade or blur under the header (Settings 562:21420, Runways
/// frames); the body runs to the header's edge unmasked.
void main() {
  for (final target in <TargetPlatform>[
    TargetPlatform.iOS,
    TargetPlatform.android,
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('header page draws nothing over the body '
          '(${target.name}, ${brightness.name})', (tester) async {
        await pumpComponent(
          tester,
          AppHeaderPage(
            heading: 'Runways',
            backLabel: 'Back',
            onBack: () {},
            body: ListView(
              children: <Widget>[for (var i = 0; i < 40; i++) Text('Row $i')],
            ),
          ),
          size: const Size(393, 852),
          platform: target,
          brightness: brightness,
        );
        final body = find.descendant(
          of: find.byType(AppHeaderPage),
          matching: find.byType(ListView),
        );
        expect(
          find.ancestor(of: body, matching: find.byType(ShaderMask)),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(AppHeaderPage),
            matching: find.byType(BackdropFilter),
          ),
          findsNothing,
        );
      });
    }
  }
}
