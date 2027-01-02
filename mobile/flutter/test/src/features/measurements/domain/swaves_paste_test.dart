import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/domain/measurement_template.dart';
import 'package:apparule/src/features/measurements/domain/swaves_paste.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

List<Measurement> _measures(Map<String, double> valuesCm) => <Measurement>[
  for (final entry in valuesCm.entries)
    Measurement(id: 'm-${entry.key}', name: entry.key, valueCm: entry.value),
];

void main() {
  final l10n = lookupAppLocalizations(const Locale('en'));

  // R9. The four texts below are the ones Swaves' own reader
  // (swaves-website src/lib/measurement-paste.ts) filled every field of the
  // template from, in centimetres, in the web round trip recorded in
  // web/src/components/dashboard/vault/swaves-paste.fixtures.ts.
  test(
    'Women in centimetres: writes the text Swaves read in the round trip',
    () {
      final text = swavesPasteText(
        _measures(const <String, double>{
          'shoulder': 40.0,
          'bust': 92.5,
          'under_bust': 78.0,
          'bust_span': 19.0,
          'waist': 74.0,
          'hip': 98.0,
          'shoulder_to_bust_point': 26.0,
          'shoulder_to_under_bust': 35.0,
          'shoulder_to_waist': 41.0,
          'half_length': 42.0,
          'waist_to_knee': 58.0,
          'gown_length': 140.0,
          'skirt_length': 80.0,
          'trouser_length': 100.0,
          'thigh': 58.4,
          'knee': 38.0,
          'sleeve_length': 58.0,
          'sleeve_width': 30.0,
        }),
        unit: MeasureUnit.cm,
        l10n: l10n,
        template: MeasurementTemplate.women,
      );
      expect(
        text,
        <String>[
          'Template: Women',
          'Shoulder: 40.0 cm',
          'Bust: 92.5 cm',
          'Under Bust: 78.0 cm',
          'Bust Span: 19.0 cm',
          'Waist: 74.0 cm',
          'Shoulder to Bust Point: 26.0 cm',
          'Shoulder to Under Bust: 35.0 cm',
          'Shoulder to Waist: 41.0 cm',
          'Half Length: 42.0 cm',
          'Waist to Knee: 58.0 cm',
          'Gown Length: 140.0 cm',
          'Skirt Length: 80.0 cm',
          'Trouser Length: 100.0 cm',
          'Thigh: 58.4 cm',
          'Knee: 38.0 cm',
          'Sleeve Length: 58.0 cm',
          'Sleeve Width: 30.0 cm',
        ].join('\n'),
      );
    },
  );

  test('Women in inches: writes the text Swaves read in the round trip', () {
    final text = swavesPasteText(
      _measures(const <String, double>{
        'shoulder': 40.0,
        'bust': 92.5,
        'under_bust': 78.0,
        'bust_span': 19.0,
        'waist': 74.0,
        'hip': 98.0,
        'shoulder_to_bust_point': 26.0,
        'shoulder_to_under_bust': 35.0,
        'shoulder_to_waist': 41.0,
        'half_length': 42.0,
        'waist_to_knee': 58.0,
        'gown_length': 140.0,
        'skirt_length': 80.0,
        'trouser_length': 100.0,
        'thigh': 58.4,
        'knee': 38.0,
        'sleeve_length': 58.0,
        'sleeve_width': 30.0,
      }),
      unit: MeasureUnit.inch,
      l10n: l10n,
      template: MeasurementTemplate.women,
    );
    expect(
      text,
      <String>[
        'Template: Women',
        'Shoulder: 15.7 in',
        'Bust: 36.4 in',
        'Under Bust: 30.7 in',
        'Bust Span: 7.5 in',
        'Waist: 29.1 in',
        'Shoulder to Bust Point: 10.2 in',
        'Shoulder to Under Bust: 13.8 in',
        'Shoulder to Waist: 16.1 in',
        'Half Length: 16.5 in',
        'Waist to Knee: 22.8 in',
        'Gown Length: 55.1 in',
        'Skirt Length: 31.5 in',
        'Trouser Length: 39.4 in',
        'Thigh: 23.0 in',
        'Knee: 15.0 in',
        'Sleeve Length: 22.8 in',
        'Sleeve Width: 11.8 in',
      ].join('\n'),
    );
  });

  test('Men in centimetres: writes the text Swaves read in the round trip', () {
    final text = swavesPasteText(
      _measures(const <String, double>{
        'shoulder': 46.0,
        'chest': 100.0,
        'waist': 86.0,
        'top_length': 75.0,
        'thigh': 60.0,
        'hip': 98.0,
        'knee': 40.0,
        'shin': 34.0,
        'waist_to_knee': 58.0,
        'trouser_length': 104.0,
        'trouser_inseam': 78.0,
        'biceps': 34.0,
        'sleeve_length': 62.0,
        'neck': 40.5,
      }),
      unit: MeasureUnit.cm,
      l10n: l10n,
      template: MeasurementTemplate.men,
    );
    expect(
      text,
      <String>[
        'Template: Men',
        'Shoulder: 46.0 cm',
        'Chest: 100.0 cm',
        'Waist: 86.0 cm',
        'Top Length: 75.0 cm',
        'Thigh: 60.0 cm',
        'Hip: 98.0 cm',
        'Knee: 40.0 cm',
        'Shin: 34.0 cm',
        'Waist to Knee: 58.0 cm',
        'Trouser Length: 104.0 cm',
        'Trouser Inseam: 78.0 cm',
        'Biceps: 34.0 cm',
        'Sleeve Length: 62.0 cm',
        'Neck: 40.5 cm',
      ].join('\n'),
    );
  });

  test('Men in inches: writes the text Swaves read in the round trip', () {
    final text = swavesPasteText(
      _measures(const <String, double>{
        'shoulder': 46.0,
        'chest': 100.0,
        'waist': 86.0,
        'top_length': 75.0,
        'thigh': 60.0,
        'hip': 98.0,
        'knee': 40.0,
        'shin': 34.0,
        'waist_to_knee': 58.0,
        'trouser_length': 104.0,
        'trouser_inseam': 78.0,
        'biceps': 34.0,
        'sleeve_length': 62.0,
        'neck': 40.5,
      }),
      unit: MeasureUnit.inch,
      l10n: l10n,
      template: MeasurementTemplate.men,
    );
    expect(
      text,
      <String>[
        'Template: Men',
        'Shoulder: 18.1 in',
        'Chest: 39.4 in',
        'Waist: 33.9 in',
        'Top Length: 29.5 in',
        'Thigh: 23.6 in',
        'Hip: 38.6 in',
        'Knee: 15.7 in',
        'Shin: 13.4 in',
        'Waist to Knee: 22.8 in',
        'Trouser Length: 40.9 in',
        'Trouser Inseam: 30.7 in',
        'Biceps: 13.4 in',
        'Sleeve Length: 24.4 in',
        'Neck: 15.9 in',
      ].join('\n'),
    );
  });

  test('leaves out a measure not taken and one Swaves has no field for', () {
    expect(
      swavesPasteText(
        _measures(const <String, double>{
          'bust': 92,
          'hip': 98,
          'posture_score': 3,
        }),
        unit: MeasureUnit.cm,
        l10n: l10n,
        template: MeasurementTemplate.women,
      ),
      'Template: Women\nBust: 92.0 cm',
    );
  });

  test('falls to the template that holds the measures when asked has none', () {
    expect(
      swavesPasteText(
        _measures(const <String, double>{'chest': 100}),
        unit: MeasureUnit.cm,
        l10n: l10n,
        template: MeasurementTemplate.women,
      ),
      'Template: Men\nChest: 100.0 cm',
    );
  });

  test('reads the template from the measures when none is given', () {
    expect(
      swavesPasteText(
        _measures(const <String, double>{'bust': 92}),
        unit: MeasureUnit.inch,
        l10n: l10n,
      ),
      startsWith('Template: Women'),
    );
    expect(
      swavesPasteText(
        _measures(const <String, double>{'chest': 100, 'neck': 40}),
        unit: MeasureUnit.inch,
        l10n: l10n,
      ),
      startsWith('Template: Men'),
    );
  });

  test('writes nothing when no measure has a Swaves field', () {
    expect(
      swavesPasteText(
        _measures(const <String, double>{'posture_score': 3}),
        unit: MeasureUnit.cm,
        l10n: l10n,
        template: MeasurementTemplate.women,
      ),
      isEmpty,
    );
    expect(
      swavesPasteText(
        const <Measurement>[],
        unit: MeasureUnit.inch,
        l10n: l10n,
      ),
      isEmpty,
    );
  });

  test('puts a unit on every measure line, one decimal', () {
    final text = swavesPasteText(
      _measures(const <String, double>{'shoulder': 42.5, 'waist': 78.5}),
      unit: MeasureUnit.inch,
      l10n: l10n,
    );
    expect(
      text.split('\n').skip(1),
      everyElement(matches(RegExp(r': \d+\.\d (cm|in)$'))),
    );
    expect(text, 'Template: Women\nShoulder: 16.7 in\nWaist: 30.9 in');
  });

  test(
    'a length to the floor and a less certain value read only to people',
    () {
      final text = swavesPasteText(
        const <Measurement>[
          Measurement(id: 'a', name: 'shoulder', valueCm: 41),
          Measurement(
            id: 'b',
            name: 'thigh',
            valueCm: 58.2,
            lessCertain: true,
          ),
          Measurement(
            id: 'c',
            name: 'trouser_length',
            valueCm: 104.5,
            toFloor: true,
          ),
        ],
        unit: MeasureUnit.cm,
        l10n: l10n,
        template: MeasurementTemplate.women,
      );
      expect(
        text,
        'Template: Women\n'
        'Shoulder: 41.0 cm\n'
        'Trouser Length, to the floor: 104.5 cm\n'
        'Thigh: 58.2 cm *\n'
        '* This one is less certain. You may want to confirm it.',
      );
    },
  );
}
