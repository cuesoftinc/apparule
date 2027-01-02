import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/public_origin.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';

/// A-11 measurement share (decisions.md, ratified 2026-07-31) — the
/// WhatsApp-to-tailor flow, web parity with
/// `web/src/components/dashboard/vault/measurements-share.ts`.
const String kApparuleLink = kPublicOrigin;

/// One set's method and values, newest set first: what [typedStandsIn] reads.
typedef MeasurementSet = ({String method, List<Measurement> measurements});

/// The sets of a person's vault, for [typedStandsIn].
List<MeasurementSet> setsOf(
  List<MeasurementSession> sessions,
) => <MeasurementSet>[
  for (final s in sessions) (method: s.method, measurements: s.measurements),
];

/// [value], or, where a photo reads it less well, the newest value the person
/// typed for that measure in any of [sets] (web `withTyped`). A typed set that
/// only repeats a photo reading keeps its mark and does not count as typed.
Measurement typedStandsIn(Measurement value, List<MeasurementSet> sets) {
  if (!value.lessCertain) return value;
  for (final set in sets) {
    for (final m in set.measurements) {
      if (m.name != value.name || m.lessCertain) continue;
      if (isManualMethod(set.method) || m.source == 'manual_correction') {
        return m;
      }
    }
  }
  return value;
}

/// Latest value per metric, first-seen order across newest-first
/// sessions (template order after a scan); see [typedStandsIn].
List<Measurement> latestMeasurements(List<MeasurementSession> sessions) {
  final sets = setsOf(sessions);
  final seen = <String>{};
  return <Measurement>[
    for (final session in sessions)
      for (final measurement in session.measurements)
        if (seen.add(measurement.name)) typedStandsIn(measurement, sets),
  ];
}

/// Behind a value a photo reads less well, wherever a list is plain text;
/// [lessCertainLine] under the list explains it.
const String kLessCertainMark = ' *';

/// The line that explains [kLessCertainMark], when one of [values] carries it.
List<String> lessCertainLine(
  Iterable<Measurement> values,
  AppLocalizations l10n,
) => <String>[
  if (values.any((m) => m.lessCertain)) '* ${l10n.measureLessCertain}',
];

/// A measure's name, saying so when the length goes to the floor.
String measureLabel(
  String name,
  AppLocalizations l10n, {
  required bool toFloor,
}) {
  final label = humanizeMeasureName(name, l10n);
  return toFloor ? l10n.measureHowToFloor(label) : label;
}

/// "My measurements (Apparule)" + one humanized line per latest value in
/// the display unit (inches by default, A-9) + the product link.
String measurementsShareText(
  List<Measurement> latest,
  AppLocalizations l10n, [
  MeasureUnit unit = MeasureUnit.inch,
]) {
  String line(Measurement m) {
    final label = measureLabel(m.name, l10n, toFloor: m.toFloor);
    final mark = m.lessCertain ? kLessCertainMark : '';
    return '$label: ${formatCm(m.valueCm, unit)}$mark';
  }

  return <String>[
    'My measurements (Apparule)',
    for (final m in latest) line(m),
    ...lessCertainLine(latest, l10n),
    kApparuleLink,
  ].join('\n');
}
