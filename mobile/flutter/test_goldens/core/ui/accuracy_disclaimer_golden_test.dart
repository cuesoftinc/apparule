import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/core/ui/accuracy_disclaimer.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_themes.dart';

/// AccuracyDisclaimer — the one estimate line (PRD-6), both themes.
void main() {
  themedGoldenTest(
    'AccuracyDisclaimer',
    fileName: 'accuracy_disclaimer',
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <Widget>[
        GoldenTestScenario(
          name: 'default',
          child: const SizedBox(width: 353, child: AccuracyDisclaimer()),
        ),
      ],
    ),
  );
}
