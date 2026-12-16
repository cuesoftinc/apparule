/// The garment length a seller may give, in cm: what the API accepts.
const double minGarmentLengthCm = 20;
const double maxGarmentLengthCm = 300;

/// The length typed (a comma counts as the decimal point), to one decimal;
/// `null` when blank or not a number in range.
double? parseGarmentLengthCm(String typed) {
  final value = double.tryParse(typed.trim().replaceAll(',', '.'));
  if (value == null ||
      value < minGarmentLengthCm ||
      value > maxGarmentLengthCm) {
    return null;
  }
  return (value * 10).round() / 10;
}

/// True when something is typed and it is not a usable length: the post
/// waits (the length is optional, a wrong one is not sent).
bool garmentLengthInvalid(String typed) =>
    typed.trim().isNotEmpty && parseGarmentLengthCm(typed) == null;
