import 'package:apparule/src/core/ui/app_switch.dart';
import 'package:apparule/src/core/ui/list_group.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  for (final brightness in Brightness.values) {
    final colors = colorsOf(brightness);
    group('AppListRow states (${brightness.name})', () {
      Future<void> pump(WidgetTester tester) => pumpComponent(
        tester,
        SizedBox(
          width: 360,
          child: AppListRow(title: 'Notifications', onPressed: () {}),
        ),
        brightness: brightness,
      );

    });
  }

  group('AppListGroup and AppListRow', () {

    testWidgets('a pressable row defaults to a chevron; a plain row has '
        'none', (tester) async {
      await pumpComponent(
        tester,
        SizedBox(
          width: 360,
          child: AppListGroup(
            children: <Widget>[
              AppListRow(title: 'Tap', onPressed: () {}),
              const AppListRow(title: 'Plain'),
            ],
          ),
        ),
      );
      expect(find.byIcon(LucideIcons.chevronRight), findsOneWidget);
    });

    testWidgets('a toggle row carries a switch that reports the flip', (
      tester,
    ) async {
      bool? flipped;
      await pumpComponent(
        tester,
        SizedBox(
          width: 360,
          child: AppListGroup(
            children: <Widget>[
              AppListRow.toggle(
                title: 'Likes',
                value: false,
                onChanged: (v) => flipped = v,
              ),
            ],
          ),
        ),
      );
      await tester.tap(find.byType(AppSwitch));
      expect(flipped, isTrue);
    });

    testWidgets('the section label is a header', (tester) async {
      await pumpComponent(tester, const AppSectionLabel('Account'));
      expect(
        tester.getSemantics(find.text('Account')),
        isSemantics(isHeader: true),
      );
    });
  });
}
