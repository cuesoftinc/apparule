import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/info_row.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  group('AppInfoRow', () {
    for (final brightness in Brightness.values) {
      testWidgets('36 px accent-tint disc, title and detail '
          '(${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          const SizedBox(
            width: 353,
            child: AppInfoRow(
              icon: AppIcons.mail,
              title: 'Your Data Is Removed',
              detail: 'Photos and measurements are deleted.',
            ),
          ),
          brightness: brightness,
        );
        expect(tester.getSize(fillOf(colors.accentTint)), const Size(36, 36));
        expect(find.byIcon(AppIcons.mail), findsOneWidget);
        expect(
          tester.widget<Text>(find.text('Your Data Is Removed')).style!.color,
          colors.textPrimary,
        );
        expect(
          tester
              .widget<Text>(find.text('Photos and measurements are deleted.'))
              .style!
              .color,
          colors.textSecondary,
        );
      });
    }
  });
}
