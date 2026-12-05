import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Calendar Day` kinds (284:1991).
enum CalendarDayKind {
  defaultKind,
  today,
  selected,
  rangeStart,
  rangeMiddle,
  rangeEnd,
  outside,
  disabled,
}

/// AppCalendarDay — the Figma `Calendar Day` (284:1991): one 44 px day cell
/// of the date picker. Selected and the range ends fill accent, the range
/// middle tints, Today is ringed, Outside and Disabled read dim and ignore
/// taps.
class AppCalendarDay extends StatelessWidget {
  const AppCalendarDay({
    required this.day,
    required this.kind,
    required this.onPressed,
    this.semanticLabel,
    super.key,
  });

  final int day;
  final CalendarDayKind kind;
  final VoidCallback? onPressed;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final inactive =
        kind == CalendarDayKind.outside || kind == CalendarDayKind.disabled;
    final filled =
        kind == CalendarDayKind.selected ||
        kind == CalendarDayKind.rangeStart ||
        kind == CalendarDayKind.rangeEnd;
    final middle = kind == CalendarDayKind.rangeMiddle;
    final radius = BorderRadius.circular(context.appRadii.full);
    return AppTapArea(
      onPressed: inactive ? null : onPressed,
      radius: radius,
      semanticLabel: semanticLabel ?? '$day',
      selected: filled || middle ? true : null,
      dim: false,
      builder: (context, state) => SizedBox.square(
        dimension: 44,
        child: Stack(
          alignment: Alignment.center,
          children: <Widget>[
            if (middle)
              Positioned.fill(child: ColoredBox(color: colors.accentTint)),
            Container(
              width: 40,
              height: 40,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: filled ? colors.accentDefault : null,
                shape: BoxShape.circle,
                border: kind == CalendarDayKind.today
                    ? Border.all(color: colors.accentDefault)
                    : null,
              ),
              child: Text(
                '$day',
                style: context.appType.body.copyWith(
                  color: filled
                      ? colors.textOnAccent
                      : inactive
                      ? colors.textSecondary.withValues(alpha: 0.5)
                      : colors.textPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// AppDateRangeGrid — the Figma `Date Picker` Mode Range (284:3283): one
/// month of [AppCalendarDay]s where two taps choose a start and an end.
/// Days outside [first] to [last] are disabled.
class AppDateRangeGrid extends StatelessWidget {
  const AppDateRangeGrid({
    required this.month,
    required this.first,
    required this.last,
    required this.start,
    required this.end,
    required this.onPick,
    this.today,
    this.weekdayLabels = const <String>['M', 'T', 'W', 'T', 'F', 'S', 'S'],
    super.key,
  });

  /// Any date in the month shown.
  final DateTime month;
  final DateTime first;
  final DateTime last;
  final DateTime? start;
  final DateTime? end;
  final DateTime? today;
  final ValueChanged<DateTime> onPick;
  final List<String> weekdayLabels;

  static DateTime _d(DateTime v) => DateTime(v.year, v.month, v.day);

  CalendarDayKind _kind(DateTime day) {
    final d = _d(day);
    if (d.isBefore(_d(first)) || d.isAfter(_d(last))) {
      return CalendarDayKind.disabled;
    }
    if (start != null && d == _d(start!)) return CalendarDayKind.rangeStart;
    if (end != null && d == _d(end!)) return CalendarDayKind.rangeEnd;
    if (start != null &&
        end != null &&
        d.isAfter(_d(start!)) &&
        d.isBefore(_d(end!))) {
      return CalendarDayKind.rangeMiddle;
    }
    if (today != null && d == _d(today!)) return CalendarDayKind.today;
    return CalendarDayKind.defaultKind;
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final firstOfMonth = DateTime(month.year, month.month);
    final lead = (firstOfMonth.weekday + 6) % 7;
    final days = DateUtils.getDaysInMonth(month.year, month.month);
    final cells = <Widget>[
      for (final label in weekdayLabels)
        SizedBox(
          height: 32,
          child: Center(
            child: Text(
              label,
              style: context.appType.caption.copyWith(
                color: colors.textSecondary,
              ),
            ),
          ),
        ),
      for (var i = 0; i < lead; i++) const SizedBox.shrink(),
      for (var day = 1; day <= days; day++)
        AppCalendarDay(
          day: day,
          kind: _kind(DateTime(month.year, month.month, day)),
          onPressed: () => onPick(DateTime(month.year, month.month, day)),
        ),
    ];
    return GridView.count(
      crossAxisCount: 7,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      childAspectRatio: 1,
      children: cells,
    );
  }
}
