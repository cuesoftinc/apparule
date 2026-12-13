import 'package:apparule/src/core/ui/app_switch.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/pump_component.dart';

void main() {
  testWidgets('a switch is one node with its name, its state and a tap', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpComponent(
      tester,
      AppSwitch(
        value: true,
        onChanged: (_) {},
        semanticLabel: 'Event Organiser',
      ),
    );

    expect(
      tester.getSemantics(find.bySemanticsLabel('Event Organiser')),
      matchesSemantics(
        label: 'Event Organiser',
        hasToggledState: true,
        isToggled: true,
        hasEnabledState: true,
        isEnabled: true,
        isFocusable: true,
        hasTapAction: true,
        hasFocusAction: true,
      ),
    );
    handle.dispose();
  });
}
