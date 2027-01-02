import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/domain/measurement_share.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Measurement _m(String name, double valueCm) =>
    Measurement(id: 'm-$name', name: name, valueCm: valueCm);

MeasurementSession _session(String id, List<Measurement> measurements) =>
    MeasurementSession(
      id: id,
      method: 'manual',
      status: SessionStatus.complete,
      createdAt: DateTime(2026, 7, 30),
      measurements: measurements,
    );

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  // A-11 share text (decisions.md) — web parity with
  // measurements-share.ts.
  test('renders header, humanized inch lines, and the link', () {
    final text = measurementsShareText(<Measurement>[
      _m('shoulder', 42.5),
      _m('shoulder_to_bust_point', 26),
    ], l10n);
    expect(
      text,
      'My measurements (Apparule)\n'
      'Shoulder: 16.7 in\n'
      'Shoulder to bust point: 10.2 in\n'
      '$kApparuleLink',
    );
  });

  test('latestMeasurements folds newest-first sessions per metric', () {
    final latest = latestMeasurements(<MeasurementSession>[
      _session('new', <Measurement>[_m('shoulder', 42.5)]),
      _session('old', <Measurement>[_m('shoulder', 41.8), _m('waist', 77.4)]),
    ]);
    expect(latest.map((m) => '${m.name} ${m.valueCm}'), <String>[
      'shoulder 42.5',
      'waist 77.4',
    ]);
  });

  group('a photo reading that is less certain', () {
    const photo = Measurement(
      id: 'p',
      name: 'shoulder',
      valueCm: 38.5,
      confidence: 0.69,
      lessCertain: true,
    );
    final scan = _session('scan', <Measurement>[
      photo,
      _m('waist', 83.5),
    ]).copyWith(method: 'mediapipe_2d_v3');

    test('gives way to what the person typed, in an older set too', () {
      final latest = latestMeasurements(<MeasurementSession>[
        scan,
        _session('typed', <Measurement>[_m('shoulder', 41), _m('waist', 80)]),
      ]);
      expect(
        latest.map((m) => '${m.name} ${m.valueCm} ${m.lessCertain}'),
        <String>['shoulder 41.0 false', 'waist 83.5 false'],
      );
    });

    test('stays, marked and explained, when nothing was typed', () {
      final text = measurementsShareText(
        latestMeasurements(<MeasurementSession>[
          scan,
          // A typed set that only repeats the reading keeps its mark.
          _session('copy', <Measurement>[photo]),
        ]),
        l10n,
        MeasureUnit.cm,
      );
      expect(
        text,
        'My measurements (Apparule)\n'
        'Shoulder: 38.5 cm *\n'
        'Waist: 83.5 cm\n'
        '* This one is less certain. You may want to confirm it.\n'
        '$kApparuleLink',
      );
    });
  });
}
