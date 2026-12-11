import 'package:apparule/src/core/ui/text_field.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

void main() {
  group('AppTextField', () {
    testWidgets('typing updates the controller and onChanged', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      final changes = <String>[];
      await pumpComponent(
        tester,
        SizedBox(
          width: 320,
          child: AppTextField(
            label: 'Height',
            controller: controller,
            onChanged: changes.add,
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), '38.5');
      expect(controller.text, '38.5');
      expect(changes, <String>['38.5']);
    });

    testWidgets('unit suffix and helper line render', (tester) async {
      await pumpComponent(
        tester,
        const SizedBox(
          width: 320,
          child: AppTextField(
            label: 'Bust',
            unit: 'in',
            helperText: 'Around the fullest part',
          ),
        ),
      );
      expect(find.text('in'), findsOneWidget);
      expect(find.text('Around the fullest part'), findsOneWidget);
    });

    testWidgets('obscureText hides the value', (tester) async {
      await pumpComponent(
        tester,
        const SizedBox(
          width: 320,
          child: AppTextField(label: 'Secret', obscureText: true),
        ),
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).obscureText,
        isTrue,
      );
    });
  });
}
