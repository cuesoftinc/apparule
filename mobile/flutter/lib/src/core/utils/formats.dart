// Formatting utilities — the Dart port of web's `src/lib/format.ts`
// measurement formatters so the two clients render the identical strings
// over the same seed narrative (mobile-implementation.md §6). Measurement
// TEXT always pairs these with `FontFeature.tabularFigures()` (design.md §2
// Type; c-series inventory tnum note). Money lives in `money.dart`.

import 'package:apparule/l10n/generated/app_localizations.dart';
import 'package:apparule/src/core/utils/format_locale.dart';
import 'package:intl/intl.dart';

/// The measurement unit toggle (MI-13) — `cm` is canonical storage;
/// `inch` is a display conversion only.
enum MeasureUnit {
  /// Centimetres (canonical).
  cm,

  /// Inches (display-side conversion, 2.54 cm/in).
  inch,
}

/// Centimetres per inch — the MI-13 display conversion factor.
const double cmPerInch = 2.54;

/// A canonical-cm range bound → the active display unit's whole-number
/// label value (gate/advisory range copy: 100–230 cm ↔ 39–91 in).
/// Validation itself stays canonical cm — this only feeds display text.
int displayBound(double valueCm, MeasureUnit unit) =>
    unit == MeasureUnit.cm ? valueCm.round() : (valueCm / cmPerInch).round();

/// One-decimal advisory bound — web/canvas parity (A-10 convergence:
/// the manual advisory reads `19.7–59.1 in`, matching the web formatter;
/// bounds landing on integers render bare, `50` not `50.0`). The height
/// gate keeps the integer [displayBound] by design (39–91 in).
String displayBoundText(double valueCm, MeasureUnit unit) {
  if (unit == MeasureUnit.cm) return valueCm.round().toString();
  final inches = (valueCm / cmPerInch * 10).round() / 10;
  return inches == inches.truncateToDouble()
      ? inches.truncate().toString()
      : inches.toStringAsFixed(1);
}

/// 42.5 → `16.7 in` — inches are the default DISPLAY unit (A-9); cm
/// renders when the unit toggle flips (MI-13). Storage stays canonical
/// cm. Always one decimal — the Figma idiom ("58.0 cm") keeps tabular
/// columns aligned ("92 cm" next to "78.5 cm" broke the tnum grid, audit
/// 2026-07-20).
String formatCm(double valueCm, [MeasureUnit unit = MeasureUnit.inch]) {
  if (!FormatLocale.isEnglish) {
    final inch = unit == MeasureUnit.inch;
    final number = localNumber(
      inch ? valueCm / cmPerInch : valueCm,
      decimals: 1,
    );
    final unitName = (inch ? _inchUnit : _cmUnit)[FormatLocale.tag];
    return '$number ${unitName ?? (inch ? 'in' : 'cm')}';
  }
  if (unit == MeasureUnit.inch) {
    return '${(valueCm / cmPerInch).toStringAsFixed(1)} in';
  }
  return '${valueCm.toStringAsFixed(1)} cm';
}

const Map<String, String> _inchUnit = <String, String>{
  'fr': 'po',
  'pt': 'pol',
  'sw': 'inchi',
  'ar': 'بوصة',
};

const Map<String, String> _cmUnit = <String, String>{'ar': 'سم'};

/// Compact social counts ("12.4k", IG-style — web `formatCount` parity).
String formatCount(int value) {
  if (!FormatLocale.isEnglish) {
    return FormatLocale.dated(
      (tag) => NumberFormat.compact(locale: tag).format(value),
      () => '$value',
    );
  }
  if (value < 1000) return '$value';
  if (value < 1000000) {
    final k = value / 1000;
    final rounded = k >= 100 ? k.roundToDouble() : (k * 10).round() / 10;
    return '${_trimTrailingZero(rounded)}k';
  }
  final m = (value / 1000000 * 10).round() / 10;
  return '${_trimTrailingZero(m)}m';
}

String _trimTrailingZero(double value) {
  return value == value.truncateToDouble()
      ? value.truncate().toString()
      : value.toString();
}

/// The display label of a measurement name from the backend (`under_bust`).
/// With [l10n] a known name reads in the app language; any other name, or no
/// [l10n], reads as the sentence-case words of the snake_case name
/// ('Shoulder to bust point'), the canvas idiom (A-10).
String humanizeMeasureName(String name, [AppLocalizations? l10n]) {
  if (l10n != null) {
    final known = switch (name) {
      'shoulder' => l10n.measureNameShoulder,
      'bust' => l10n.measureNameBust,
      'under_bust' => l10n.measureNameUnderBust,
      'bust_span' => l10n.measureNameBustSpan,
      'waist' => l10n.measureNameWaist,
      'hip' => l10n.measureNameHip,
      'shoulder_to_bust_point' => l10n.measureNameShoulderToBustPoint,
      'shoulder_to_under_bust' => l10n.measureNameShoulderToUnderBust,
      'shoulder_to_waist' => l10n.measureNameShoulderToWaist,
      'half_length' => l10n.measureNameHalfLength,
      'waist_to_knee' => l10n.measureNameWaistToKnee,
      'gown_length' => l10n.measureNameGownLength,
      'skirt_length' => l10n.measureNameSkirtLength,
      'trouser_length' => l10n.measureNameTrouserLength,
      'thigh' => l10n.measureNameThigh,
      'knee' => l10n.measureNameKnee,
      'sleeve_length' => l10n.measureNameSleeveLength,
      'sleeve_width' => l10n.measureNameSleeveWidth,
      'chest' => l10n.measureNameChest,
      'top_length' => l10n.measureNameTopLength,
      'shin' => l10n.measureNameShin,
      'trouser_inseam' => l10n.measureNameTrouserInseam,
      'biceps' => l10n.measureNameBiceps,
      'neck' => l10n.measureNameNeck,
      _ => null,
    };
    if (known != null) return known;
  }
  final words = name.split('_').where((word) => word.isNotEmpty).join(' ');
  if (words.isEmpty) return words;
  return words[0].toUpperCase() + words.substring(1);
}

// ---------------------------------------------------------------------------
// Timestamp text — the Dart port of web format.ts' relative/absolute
// labels, reading the DateTime's own fields (the seed derives instants
// from one injected clock, so phone and dashboard render the same story).
// ---------------------------------------------------------------------------

const List<String> _months = <String>[
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', //
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

/// Relative label for meta lines — the social "2h" idiom (web `formatAgo`
/// parity): `now` → `3h` → `3d` → `2w`, then the absolute `22 May`.
String formatAgo(DateTime at, {DateTime? now}) {
  final reference = now ?? DateTime.now();
  final elapsed = reference.difference(at);
  final days = elapsed.inDays;
  if (!FormatLocale.isEnglish) return _agoLocal(at, elapsed);
  if (days <= 0) {
    final hours = elapsed.inHours;
    if (hours <= 0) {
      final minutes = elapsed.inMinutes;
      return minutes <= 0 ? 'now' : '${minutes}m';
    }
    return '${hours}h';
  }
  if (days < 7) return '${days}d';
  if (days < 30) return '${days ~/ 7}w';
  return formatDayMonth(at);
}

const Map<String, List<String>> _agoWords = <String, List<String>>{
  // now, minutes, hours, days, weeks
  'fr': <String>['à l’instant', 'min', 'h', 'j', 'sem'],
  'pt': <String>['agora', 'min', 'h', 'd', 'sem'],
  'sw': <String>['sasa', 'dk', 'saa', 'siku', 'wiki'],
  'ar': <String>['الآن', 'د', 'س', 'ي', 'أ'],
};

String _agoLocal(DateTime at, Duration elapsed) {
  final words = _agoWords[FormatLocale.tag] ?? _agoWords['fr']!;
  String unit(int n, String word) => '${localNumber(n)} $word';
  if (elapsed.inDays <= 0) {
    if (elapsed.inHours <= 0) {
      return elapsed.inMinutes <= 0
          ? words[0]
          : unit(elapsed.inMinutes, words[1]);
    }
    return unit(elapsed.inHours, words[2]);
  }
  if (elapsed.inDays < 7) return unit(elapsed.inDays, words[3]);
  if (elapsed.inDays < 30) return unit(elapsed.inDays ~/ 7, words[4]);
  return formatDayMonth(at);
}

String _local(
  DateFormat Function(String tag) pattern,
  DateTime at,
  String Function() english,
) => FormatLocale.isEnglish
    ? english()
    : FormatLocale.dated((tag) => pattern(tag).format(at.toLocal()), english);

/// `22 May` (web `formatDateUtc` parity — the ≥30d fallback).
String formatDayMonth(DateTime at) {
  final local = at.toLocal();
  return _local(
    DateFormat.MMMd,
    local,
    () => '${local.day} ${_months[local.month - 1]}',
  );
}

/// `13:58` — wall-clock stamp (per-bubble thread times, web
/// `formatTimeUtc` parity).
String formatClock(DateTime at) {
  final local = at.toLocal();
  return _local(DateFormat.Hm, local, () {
    String pad(int n) => n.toString().padLeft(2, '0');
    return '${pad(local.hour)}:${pad(local.minute)}';
  });
}

/// `Jul 10, 09:14` — timeline / older thread stamps (web
/// `formatDateTimeUtc` parity).
String formatDateClock(DateTime at) {
  final local = at.toLocal();
  return FormatLocale.isEnglish
      ? '${_months[local.month - 1]} ${local.day}, ${formatClock(local)}'
      : '${formatMonthDay(local)}, ${formatClock(local)}';
}

/// `Jul 12, 2026` — the C5 snapshot-picker date idiom.
String formatMonthDayYear(DateTime at) {
  final local = at.toLocal();
  return _local(
    DateFormat.yMMMd,
    local,
    () => '${_months[local.month - 1]} ${local.day}, ${local.year}',
  );
}

/// `Jul 16` — the C14 ledger meta idiom (canvas 267:8613 dates).
String formatMonthDay(DateTime at) {
  final local = at.toLocal();
  return _local(
    DateFormat.MMMd,
    local,
    () => '${_months[local.month - 1]} ${local.day}',
  );
}

const List<String> _weekdays = <String>[
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
];

/// `Sat 5 Dec · 7 PM` — the Live Tile date chip; minutes only when not on
/// the hour (`7:30 PM`).
String formatEventStamp(DateTime instant) {
  final at = instant.toLocal();
  if (!FormatLocale.isEnglish) {
    return FormatLocale.dated(
      (tag) =>
          '${DateFormat.MMMEd(tag).format(at)} · '
          '${DateFormat.jm(tag).format(at)}',
      () => '${at.day} ${_months[at.month - 1]}',
    );
  }
  final hour12 = at.hour % 12 == 0 ? 12 : at.hour % 12;
  final minutes = at.minute == 0
      ? ''
      : ':${at.minute.toString().padLeft(2, '0')}';
  final suffix = at.hour < 12 ? 'AM' : 'PM';
  return '${_weekdays[at.weekday - 1]} ${at.day} ${_months[at.month - 1]}'
      ' · $hour12$minutes $suffix';
}
