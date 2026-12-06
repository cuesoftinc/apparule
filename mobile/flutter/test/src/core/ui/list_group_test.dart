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

      testWidgets('Default draws no state layer and no ring', (tester) async {
        await pump(tester);
        expect(fillOf(colors.overlayHover), findsNothing);
        expect(fillOf(colors.overlayPressed), findsNothing);
        expect(focusRingOf(colors.focusRing), findsNothing);
      });

      testWidgets('Hover draws the hover layer', (tester) async {
        await pump(tester);
        await hoverOver(tester, find.text('Notifications'));
        expect(fillOf(colors.overlayHover), findsWidgets);
      });

      testWidgets('Pressed draws the pressed layer and releases', (
        tester,
      ) async {
        await pump(tester);
        final gesture = await pressDown(tester, find.text('Notifications'));
        expect(fillOf(colors.overlayPressed), findsWidgets);
        await gesture.up();
        await tester.pump(const Duration(milliseconds: 300));
        expect(fillOf(colors.overlayPressed), findsNothing);
      });

      testWidgets('Focus draws the 2 px focus ring', (tester) async {
        await pump(tester);
        await tabFocus(tester);
        expect(focusRingOf(colors.focusRing), findsWidgets);
      });
    });
  }

  group('AppListGroup and AppListRow', () {
    for (final brightness in Brightness.values) {
      testWidgets('the group is a surface card with hairline dividers '
          '(${brightness.name})', (tester) async {
        final colors = colorsOf(brightness);
        await pumpComponent(
          tester,
          SizedBox(
            width: 360,
            child: AppListGroup(
              children: <Widget>[
                AppListRow(title: 'One', detail: 'First', onPressed: () {}),
                AppListRow(title: 'Two', onPressed: () {}),
              ],
            ),
          ),
          brightness: brightness,
        );

        expect(fillOf(colors.bgSurface), findsWidgets);
        expect(find.byType(Divider), findsOneWidget);
        expect(
          tester.widget<Divider>(find.byType(Divider)).color,
          colors.lineHairline,
        );
        expect(find.text('First'), findsOneWidget);
        expect(
          tester.widget<Text>(find.text('One')).style!.color,
          colors.textPrimary,
        );
        expect(
          tester.widget<Text>(find.text('First')).style!.color,
          colors.textSecondary,
        );
      });
    }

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
