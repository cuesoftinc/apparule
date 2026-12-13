import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_switch.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  group('AppFlatRow', () {
    testWidgets('a pressable row defaults to a chevron; a plain row has '
        'none', (tester) async {
      await pumpComponent(
        tester,
        SizedBox(
          width: 360,
          child: Column(
            children: <Widget>[
              AppFlatRow(title: 'Tap', onPressed: () {}),
              const AppFlatRow(title: 'Plain', chevron: false),
            ],
          ),
        ),
      );
      expect(find.byIcon(AppIcons.chevronRight), findsOneWidget);
    });

    testWidgets('a toggle row flips from the switch and from the row', (
      tester,
    ) async {
      final flips = <bool>[];
      await pumpComponent(
        tester,
        SizedBox(
          width: 360,
          child: AppFlatRow.toggle(
            title: 'Likes',
            value: false,
            onChanged: flips.add,
          ),
        ),
      );
      await tester.tap(find.byType(AppSwitch));
      await tester.tap(find.text('Likes'));
      expect(flips, <bool>[true, true]);
    });

    testWidgets('a value line shows its label and value', (tester) async {
      await pumpComponent(
        tester,
        const SizedBox(
          width: 360,
          child: AppFlatRow.valueLine(title: 'Total', value: '₦5,000'),
        ),
      );
      expect(find.text('Total'), findsOneWidget);
      expect(find.text('₦5,000'), findsOneWidget);
    });
  });
}
