import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/presentation/height_suspect_note.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/pump_app.dart';

const String _hint =
    'Double-check your height. These results don’t look right for the '
    'height you entered.';

MeasurementSession _session({String method = 'mediapipe_2d_v2', bool? flag}) =>
    MeasurementSession(
      id: 's',
      method: method,
      status: SessionStatus.pendingSave,
      measurements: const <Measurement>[],
      createdAt: DateTime(2026, 12, 10),
      heightSuspectFlag: flag,
    );

void main() {
  group('MeasurementSession.heightSuspect', () {
    test('is the API flag, false without one', () {
      expect(_session(flag: true).heightSuspect, isTrue);
      expect(_session(flag: false).heightSuspect, isFalse);
      expect(_session().heightSuspect, isFalse);
    });

    test('a manual entry has no height to doubt', () {
      expect(_session(method: 'manual', flag: true).heightSuspect, isFalse);
    });
  });

  group('HeightSuspectNote', () {
    testWidgets('asks to double-check the height on a flagged scan', (
      tester,
    ) async {
      await tester.pumpApp(HeightSuspectNote(session: _session(flag: true)));

      expect(find.text(_hint), findsOneWidget);
    });

    testWidgets('says nothing on a scan the API did not flag', (tester) async {
      await tester.pumpApp(HeightSuspectNote(session: _session(flag: false)));

      expect(find.text(_hint), findsNothing);
    });
  });
}
