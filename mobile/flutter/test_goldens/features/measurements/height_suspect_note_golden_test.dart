import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/presentation/height_suspect_note.dart';
import 'package:material_ui/material_ui.dart';

import '../../helpers/golden_themes.dart';

MeasurementSession _scan({required bool flagged}) => MeasurementSession(
  id: 'sess-height',
  method: 'mediapipe_2d_v2',
  status: SessionStatus.pendingSave,
  measurements: const <Measurement>[],
  createdAt: DateTime(2026, 12, 10),
  heightSuspectFlag: flagged,
);

/// F2-4: the double-check-your-height line on a capture result, both themes.
void main() {
  themedGoldenTest(
    'Height hint on a capture result',
    fileName: 'height_suspect_note',
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <Widget>[
        GoldenTestScenario(
          name: 'flagged scan',
          child: SizedBox(
            width: 390,
            child: HeightSuspectNote(session: _scan(flagged: true)),
          ),
        ),
        GoldenTestScenario(
          name: 'not flagged · nothing shows',
          child: SizedBox(
            width: 390,
            height: 24,
            child: HeightSuspectNote(session: _scan(flagged: false)),
          ),
        ),
      ],
    ),
  );
}
