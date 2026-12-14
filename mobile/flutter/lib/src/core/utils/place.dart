/// A place line ("Landmark Centre, Lagos"): empty parts and a part that
/// repeats an earlier one, ignoring case (a venue named for its city, a city
/// equal to its state), are dropped. Mirrors the web's `joinPlace`.
String joinPlace(Iterable<String?> parts, {String separator = ', '}) {
  final seen = <String>{};
  final out = <String>[];
  for (final part in parts) {
    final text = part?.trim() ?? '';
    if (text.isEmpty || !seen.add(text.toLowerCase())) continue;
    out.add(text);
  }
  return out.join(separator);
}
