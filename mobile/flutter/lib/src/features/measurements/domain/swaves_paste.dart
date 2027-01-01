import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/domain/measurement_share.dart';
import 'package:apparule/src/features/measurements/domain/measurement_template.dart';

/// Swaves' own measure labels per template, in its field order
/// (swaves-website `src/models/static/measurements-group.ts`); a measure
/// Swaves has no field for is not written.
const Map<MeasurementTemplate, List<(String, String)>> _swavesFields =
    <MeasurementTemplate, List<(String, String)>>{
      MeasurementTemplate.women: <(String, String)>[
        ('shoulder', 'Shoulder'),
        ('bust', 'Bust'),
        ('under_bust', 'Under Bust'),
        ('bust_span', 'Bust Span'),
        ('waist', 'Waist'),
        ('shoulder_to_bust_point', 'Shoulder to Bust Point'),
        ('shoulder_to_under_bust', 'Shoulder to Under Bust'),
        ('shoulder_to_waist', 'Shoulder to Waist'),
        ('half_length', 'Half Length'),
        ('waist_to_knee', 'Waist to Knee'),
        ('gown_length', 'Gown Length'),
        ('skirt_length', 'Skirt Length'),
        ('trouser_length', 'Trouser Length'),
        ('thigh', 'Thigh'),
        ('knee', 'Knee'),
        ('sleeve_length', 'Sleeve Length'),
        ('sleeve_width', 'Sleeve Width'),
      ],
      MeasurementTemplate.men: <(String, String)>[
        ('shoulder', 'Shoulder'),
        ('chest', 'Chest'),
        ('waist', 'Waist'),
        ('top_length', 'Top Length'),
        ('thigh', 'Thigh'),
        ('hip', 'Hip'),
        ('knee', 'Knee'),
        ('shin', 'Shin'),
        ('waist_to_knee', 'Waist to Knee'),
        ('trouser_length', 'Trouser Length'),
        ('trouser_inseam', 'Trouser Inseam'),
        ('biceps', 'Biceps'),
        ('sleeve_length', 'Sleeve Length'),
        ('neck', 'Neck'),
      ],
    };

/// The text Swaves' paste reader fills its measurement fields from: a
/// `Template:` line, then one `Label: value unit` line per [latest] measure
/// Swaves has a field for, to one decimal. A measure with no unit would be
/// read as inches, so every line carries its own. Empty when none match.
///
/// Swaves cuts to what it is given, so a length to the floor and a value a
/// photo reads less well carry a label or mark its reader does not take: a
/// person reads them and Swaves leaves those fields empty.
///
/// [template] null reads as the template holding the most of [latest];
/// a template that matches none of them falls to the other.
String swavesPasteText(
  Iterable<Measurement> latest, {
  required MeasureUnit unit,
  required AppLocalizations l10n,
  MeasurementTemplate? template,
}) {
  final byName = <String, Measurement>{
    for (final measurement in latest) measurement.name: measurement,
  };
  String line(String label, Measurement m) {
    final name = m.toFloor ? l10n.measureHowToFloor(label) : label;
    final mark = m.lessCertain ? kLessCertainMark : '';
    return '$name: ${formatCm(m.valueCm, unit)}$mark';
  }

  List<String> linesFor(MeasurementTemplate which) => <String>[
    for (final (key, label) in _swavesFields[which]!)
      if (byName[key] case final measurement?) line(label, measurement),
  ];

  final women = linesFor(MeasurementTemplate.women);
  final men = linesFor(MeasurementTemplate.men);
  final chosen =
      template ??
      (men.length > women.length
          ? MeasurementTemplate.men
          : MeasurementTemplate.women);
  var picked = chosen == MeasurementTemplate.men ? men : women;
  var pickedTemplate = chosen;
  if (picked.isEmpty) {
    pickedTemplate = chosen == MeasurementTemplate.men
        ? MeasurementTemplate.women
        : MeasurementTemplate.men;
    picked = pickedTemplate == MeasurementTemplate.men ? men : women;
  }
  if (picked.isEmpty) return '';
  final name = pickedTemplate == MeasurementTemplate.men ? 'Men' : 'Women';
  return <String>[
    'Template: $name',
    ...picked,
    ...lessCertainLine(<Measurement>[
      for (final (key, _) in _swavesFields[pickedTemplate]!) ?byName[key],
    ], l10n),
  ].join('\n');
}
