import 'package:apparule/src/core/ui/app_time_sheet.dart';
import 'package:material_ui/material_ui.dart' show TimeOfDay;

const List<String> _months = <String>[
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

const List<String> _weekdays = <String>[
  'Mon',
  'Tue',
  'Wed',
  'Thu',
  'Fri',
  'Sat',
  'Sun',
];

/// `Dec`, the short month of a date block.
String liveMonth(DateTime at) => _months[at.month - 1];

/// `12 to 13 Dec 2026`, or `30 Nov to 2 Dec 2026` across months.
String liveDateRange(DateTime first, DateTime last) {
  if (first.year == last.year &&
      first.month == last.month &&
      first.day == last.day) {
    return '${first.day} ${liveMonth(first)} ${first.year}';
  }
  if (first.year == last.year && first.month == last.month) {
    return '${first.day} to ${last.day} ${liveMonth(last)} ${last.year}';
  }
  final start = first.year == last.year
      ? '${first.day} ${liveMonth(first)}'
      : '${first.day} ${liveMonth(first)} ${first.year}';
  return '$start to ${last.day} ${liveMonth(last)} ${last.year}';
}

/// `Sat 5 Dec`.
String liveDay(DateTime at) =>
    '${_weekdays[at.weekday - 1]} ${at.day} ${liveMonth(at)}';

/// `Sat 5 Dec 2026`.
String liveDayYear(DateTime at) => '${liveDay(at)} ${at.year}';

/// `7:00 PM`.
String liveTime(DateTime at) =>
    AppTimeSheet.formatTime(TimeOfDay(hour: at.hour, minute: at.minute));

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
