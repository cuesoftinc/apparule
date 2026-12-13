import 'package:apparule/src/core/l10n/l10n.dart';

/// The head to toe sections of the Measure sheet.
enum MeasureGroup {
  upperBody,
  torso,
  arms,
  lowerBody,
  other;

  String label(AppLocalizations l10n) => switch (this) {
    upperBody => l10n.measureGroupUpperBody,
    torso => l10n.measureGroupTorso,
    arms => l10n.measureGroupArms,
    lowerBody => l10n.measureGroupLowerBody,
    other => l10n.measureGroupOther,
  };
}

/// The section a measurement name sits in; a name the app does not know goes
/// last, under Other.
MeasureGroup measureGroupOf(String name) => switch (name) {
  'shoulder' ||
  'chest' ||
  'bust' ||
  'under_bust' ||
  'bust_span' ||
  'neck' => MeasureGroup.upperBody,
  'waist' ||
  'hip' ||
  'shoulder_to_bust_point' ||
  'shoulder_to_under_bust' ||
  'shoulder_to_waist' ||
  'half_length' ||
  'top_length' => MeasureGroup.torso,
  'sleeve_length' || 'sleeve_width' || 'biceps' => MeasureGroup.arms,
  'waist_to_knee' ||
  'thigh' ||
  'knee' ||
  'shin' ||
  'trouser_length' ||
  'trouser_inseam' ||
  'gown_length' ||
  'skirt_length' => MeasureGroup.lowerBody,
  _ => MeasureGroup.other,
};

/// [items] sorted into the sections head to toe, each keeping the order it
/// came in; a section with nothing in it is left out.
List<(MeasureGroup, List<T>)> groupHeadToToe<T>(
  Iterable<T> items,
  String Function(T item) nameOf,
) {
  final byGroup = <MeasureGroup, List<T>>{};
  for (final item in items) {
    (byGroup[measureGroupOf(nameOf(item))] ??= <T>[]).add(item);
  }
  return <(MeasureGroup, List<T>)>[
    for (final group in MeasureGroup.values)
      if (byGroup[group] != null) (group, byGroup[group]!),
  ];
}

/// Where a ring sits on the body, as fractions of the figure's height: the
/// distance of its line from the top of the figure, and its width. The
/// fractions are those of the approved frames (Measure redesign).
typedef RingMark = ({double y, double width});

/// The measurements the body draws a ring for. Every other measurement still
/// selects its row, and the body shows nothing for it.
const Map<String, RingMark> kRingMarks = <String, RingMark>{
  'bust': (y: 0.273, width: 0.175),
  'chest': (y: 0.273, width: 0.175),
  'under_bust': (y: 0.312, width: 0.168),
  'waist': (y: 0.360, width: 0.161),
  'hip': (y: 0.513, width: 0.228),
};

/// The rings drawn faint on the body whether or not one is selected: the
/// bust (or chest), waist and hip.
const List<String> kKeyRings = <String>['bust', 'chest', 'waist', 'hip'];
