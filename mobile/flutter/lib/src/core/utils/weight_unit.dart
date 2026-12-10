import 'package:apparule/src/core/utils/height_unit.dart';

/// The optional weight gate (R38): 25 to 300 kg, the measure API's range.
const double kMinWeightKg = 25;
const double kMaxWeightKg = 300;

/// Pounds in a kilogram.
const double lbPerKg = 2.20462;

/// The weight unit that goes with the account's height unit: pounds beside
/// feet and inches, kilograms beside centimetres.
bool weightInPounds(HeightUnit unit) => unit == HeightUnit.ftIn;

/// Whether [kg] sits inside the weight gate.
bool weightInRange(double? kg) =>
    kg != null && kg >= kMinWeightKg && kg <= kMaxWeightKg;

/// Kilograms rounded to 0.1.
double roundKg(double kg) => (kg * 10).round() / 10;

/// The canonical kg a typed [raw] number means in the unit; null while empty
/// or not a number.
double? parseWeightKg(String raw, {required bool pounds}) {
  final value = double.tryParse(raw.trim());
  if (value == null) return null;
  return roundKg(pounds ? value / lbPerKg : value);
}

/// The number a box shows for [kg] in the unit, whole pounds or 0.1 kg.
String weightBoxText(double kg, {required bool pounds}) =>
    pounds ? '${(kg * lbPerKg).round()}' : trimNumber(roundKg(kg));

/// `25 to 300 kg` or `55 to 661 lb`.
String weightRangeText({required bool pounds}) => pounds
    ? '${(kMinWeightKg * lbPerKg).round()} to '
          '${(kMaxWeightKg * lbPerKg).round()} lb'
    : '${kMinWeightKg.round()} to ${kMaxWeightKg.round()} kg';
