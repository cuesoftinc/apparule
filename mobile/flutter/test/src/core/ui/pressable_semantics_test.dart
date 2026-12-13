import 'package:apparule/src/core/ui/list_group.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/pump_component.dart';

void main() {
  testWidgets('a pressable list row is one button named by its title', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpComponent(
      tester,
      AppListGroup(
        children: <Widget>[
          AppListRow(
            title: 'Become a Designer',
            detail: 'Sell made to measure looks',
            onPressed: () {},
          ),
        ],
      ),
    );

    final named = find.bySemanticsLabel(
      RegExp('Become a Designer.*Sell made to measure looks', dotAll: true),
    );
    expect(named, findsOneWidget);
    expect(
      tester
          .getSemantics(named)
          .getSemanticsData()
          .hasAction(SemanticsAction.tap),
      isTrue,
    );
    handle.dispose();
  });
}
