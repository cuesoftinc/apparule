import 'package:intl/intl.dart';

/// The language tag dates, numbers and money are written in. The app root sets
/// it from the active locale; the formatters read it, so a screen needs no
/// locale of its own to write a date.
abstract final class FormatLocale {
  /// The active language code, set by the app root.
  static String language = 'en';

  static String get tag => language;

  /// English keeps the app's own short forms (`12.4k`, `3h`, `22 May`).
  static bool get isEnglish => language == 'en';

  static bool get isArabic => language == 'ar';

  /// Runs [read] with the locale's intl data; a locale intl has no data for
  /// reads as English.
  static String dated(
    String Function(String tag) read,
    String Function() fallback,
  ) {
    try {
      return read(language);
    } on Object {
      return fallback();
    }
  }
}

/// A number in the locale's digits, grouping and decimal mark.
String localNumber(num value, {int decimals = 0}) =>
    NumberFormat.decimalPatternDigits(
      locale: FormatLocale.tag,
      decimalDigits: decimals,
    ).format(value);
