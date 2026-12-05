import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/media_pill.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart' show colorsOf, pumpComponent;

void main() {
  group('AppMediaPill', () {
    for (final brightness in Brightness.values) {
      testWidgets('${brightness.name}: media glass, rim and on-media label', (
        tester,
      ) async {
        await pumpComponent(
          tester,
          const AppMediaPill(label: 'Runway Walk', icon: AppIcons.play),
          brightness: brightness,
        );
        final colors = colorsOf(brightness);
        final box = tester.widget<DecoratedBox>(
          find
              .descendant(
                of: find.byType(AppMediaPill),
                matching: find.byType(DecoratedBox),
              )
              .first,
        );
        final decoration = box.decoration as BoxDecoration;
        expect(decoration.color, AppMediaPill.fill);
        expect((decoration.border! as Border).top.color, AppMediaPill.rim);
        expect(
          tester.widget<Text>(find.text('Runway Walk')).style?.color,
          colors.textOnMedia,
        );
        expect(tester.widget<Icon>(find.byType(Icon)).size, 14);
        expect(tester.getSize(find.byType(AppMediaPill)).height, 30);
      });
    }

    testWidgets('without an icon it draws the label alone', (tester) async {
      await pumpComponent(tester, const AppMediaPill(label: 'Made'));
      expect(find.byType(Icon), findsNothing);
    });
  });
}
