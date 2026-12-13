import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  testWidgets('AppValueLine sets label and figure by emphasis', (tester) async {
    final weights = <AppValueLineEmphasis, (FontWeight?, FontWeight?)>{};
    for (final emphasis in AppValueLineEmphasis.values) {
      await pumpComponent(
        tester,
        AppValueLine(label: 'Label', value: '12', emphasis: emphasis),
      );
      weights[emphasis] = (
        tester.widget<Text>(find.text('Label')).style?.fontWeight,
        tester.widget<Text>(find.text('12')).style?.fontWeight,
      );
      expect(
        tester.widget<Text>(find.text('12')).style?.fontFeatures,
        isNotEmpty,
      );
    }
    expect(
      weights[AppValueLineEmphasis.none]!.$1,
      weights[AppValueLineEmphasis.none]!.$2,
    );
    expect(
      weights[AppValueLineEmphasis.value]!.$1,
      isNot(weights[AppValueLineEmphasis.value]!.$2),
    );
    expect(
      weights[AppValueLineEmphasis.total]!.$1,
      weights[AppValueLineEmphasis.total]!.$2,
    );
    expect(
      weights[AppValueLineEmphasis.total]!.$2,
      weights[AppValueLineEmphasis.value]!.$2,
    );
  });

  testWidgets('AppFlatRow.trailing draws its third line and hairline', (
    tester,
  ) async {
    await pumpComponent(
      tester,
      const AppFlatRow.trailing(
        title: 'Title',
        detail: 'Detail',
        extra: Text('Extra'),
        divider: true,
        inset: 0,
        trailing: SizedBox.shrink(),
      ),
    );
    expect(find.text('Title'), findsOneWidget);
    expect(find.text('Detail'), findsOneWidget);
    expect(find.text('Extra'), findsOneWidget);
  });
}
