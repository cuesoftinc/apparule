import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/app_time_sheet.dart';
import 'package:apparule/src/core/utils/format_locale.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart' show TimeOfDay;

String _formatted(DateTime at, String pattern) => FormatLocale.dated(
  (tag) => DateFormat(pattern, tag).format(at.toLocal()),
  () => DateFormat(pattern, 'en').format(at.toLocal()),
);

/// `Dec`, the short month of a date block.
String liveMonth(DateTime at) => _formatted(at, 'MMM');

/// `12 to 13 Dec 2026`, or `30 Nov to 2 Dec 2026` across months.
String liveDateRange(AppLocalizations l10n, DateTime first, DateTime last) {
  if (first.year == last.year &&
      first.month == last.month &&
      first.day == last.day) {
    return '${first.day} ${liveMonth(first)} ${first.year}';
  }
  if (first.year == last.year && first.month == last.month) {
    return l10n.miscDateRangeTo(
      '${first.day}',
      '${last.day} ${liveMonth(last)} ${last.year}',
    );
  }
  final start = first.year == last.year
      ? '${first.day} ${liveMonth(first)}'
      : '${first.day} ${liveMonth(first)} ${first.year}';
  return l10n.miscDateRangeTo(
    start,
    '${last.day} ${liveMonth(last)} ${last.year}',
  );
}

/// `Sat 5 Dec`.
String liveDay(DateTime at) {
  final local = at.toLocal();
  return '${_formatted(local, 'EEE')} ${local.day} ${liveMonth(local)}';
}

/// `Sat 5 Dec 2026`.
String liveDayYear(DateTime at) => '${liveDay(at)} ${at.toLocal().year}';

/// `7:00 PM`.
String liveTime(DateTime at) {
  final local = at.toLocal();
  return AppTimeSheet.formatTime(
    TimeOfDay(hour: local.hour, minute: local.minute),
  );
}

/// `Sat 5 Dec 2026 · 7:00 PM`.
String liveDayTime(DateTime at) => '${liveDayYear(at)} · ${liveTime(at)}';

/// `42:18`, or `1:02:03` past an hour.
String liveDuration(int seconds) {
  final h = seconds ~/ 3600;
  final m = (seconds % 3600) ~/ 60;
  final s = seconds % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}
