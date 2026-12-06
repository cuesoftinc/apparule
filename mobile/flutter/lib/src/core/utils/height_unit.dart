import 'package:apparule/src/core/utils/formats.dart';

/// How a person enters and reads their height (C68): feet and inches, or
/// centimetres. Storage is always canonical cm.
enum HeightUnit {
  /// Feet and inches (two boxes).
  ftIn,

  /// Centimetres (one box).
  cm,
}

/// The height gate (flows/vault.md §1): 100 to 230 cm, 3 ft 3 in to 7 ft 7 in.
const double kMinHeightCm = 100;
const double kMaxHeightCm = 230;

/// Regions that quote a person's height in feet and inches.
const Set<String> kFeetInchesRegions = <String>{
  'US', 'GB', 'NG', 'LR', 'MM', 'CA', 'IE', 'IN', 'PK', 'GH', 'BS', 'BZ', //
  'KY', 'PR', 'GU', 'VI', 'AS', 'MP', 'FK', 'GI', 'JE', 'GG', 'IM', 'AG',
  'BB', 'DM', 'GD', 'KN', 'LC', 'VC', 'JM', 'TT', 'SL', 'ZM',
};

/// The starting unit for a phone region: feet and inches where people quote
/// height that way, centimetres everywhere else (and when the region is
/// unknown).
HeightUnit heightUnitForRegion(String? countryCode) {
  if (countryCode == null) return HeightUnit.cm;
  return kFeetInchesRegions.contains(countryCode.toUpperCase())
      ? HeightUnit.ftIn
      : HeightUnit.cm;
}

/// Feet and inches of a canonical cm height, inches on the nearest half.
typedef FeetInches = ({int feet, double inches});

/// 172.7 cm → 5 ft 8 in; 173.9 cm → 5 ft 8.5 in. Inches land on whole or half
/// values, never 12.
FeetInches feetInchesOf(double cm) {
  final halves = (cm / cmPerInch * 2).round();
  return (feet: halves ~/ 24, inches: (halves % 24) / 2);
}

/// Feet and inches → canonical cm, rounded to 0.1 cm.
double cmOfFeetInches(num feet, num inches) =>
    ((feet * 12 + inches) * cmPerInch * 10).round() / 10;

/// Rounds a cm value to 0.1 cm (the cm box's resolution).
double roundCm(double cm) => (cm * 10).round() / 10;

/// `5` for 5.0, `8.5` for 8.5, `172.7` for 172.7.
String trimNumber(double value) => value == value.truncateToDouble()
    ? value.truncate().toString()
    : value.toString();

/// 172.7 → `5 ft 8 in` (feet and inches), `172.7 cm` (centimetres), 173 →
/// `173 cm`.
String formatHeight(double cm, [HeightUnit unit = HeightUnit.ftIn]) {
  if (unit == HeightUnit.cm) return '${trimNumber(roundCm(cm))} cm';
  final (:feet, :inches) = feetInchesOf(cm);
  return '$feet ft ${trimNumber(inches)} in';
}

/// The gate's bounds in [unit] words: `3 ft 3 in to 7 ft 7 in` or
/// `100 to 230 cm`.
String heightRangeText(HeightUnit unit) {
  if (unit == HeightUnit.cm) {
    return '${kMinHeightCm.round()} to ${kMaxHeightCm.round()} cm';
  }
  String ftIn(double cm) {
    final total = (cm / cmPerInch).round();
    return '${total ~/ 12} ft ${total % 12} in';
  }

  return '${ftIn(kMinHeightCm)} to ${ftIn(kMaxHeightCm)}';
}

/// Whether [cm] sits inside the height gate.
bool heightInRange(double? cm) =>
    cm != null && cm >= kMinHeightCm && cm <= kMaxHeightCm;

/// The cm value two feet and inches boxes hold, or null when a box is empty
/// of a foot, or holds a value outside 0 to 11.99 inches.
double? parseFeetInches(String feet, String inches) {
  final ft = int.tryParse(feet.trim());
  if (ft == null) return null;
  final raw = inches.trim();
  final inch = raw.isEmpty ? 0.0 : double.tryParse(raw);
  if (inch == null || inch < 0 || inch > 11.99) return null;
  return cmOfFeetInches(ft, inch);
}

/// The cm value the centimetre box holds, or null when empty or not a number.
double? parseCentimetres(String raw) {
  final cm = double.tryParse(raw.trim());
  return cm == null ? null : roundCm(cm);
}
