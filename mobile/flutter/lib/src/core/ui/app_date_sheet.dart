import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/radius_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the designed date picker in a sheet and returns the chosen day
/// (date only), or `null` when dismissed. A month grid of tappable days over
/// a previous and next month control; days outside [first] to [last] are
/// disabled. The Figma file has no date picker master yet, so it composes
/// the Icon Button, Button and Sheet masters. Given the field it opens from
/// ([anchor]), an iPad window shows it as a popover beside that field
/// ([Sheet.showAnchored]).
Future<DateTime?> showAppDateSheet(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  required String previousMonthLabel,
  required String nextMonthLabel,
  required DateTime initial,
  required DateTime first,
  required DateTime last,
  BuildContext? anchor,
}) {
  final grid = Builder(
    builder: (sheetContext) => AppDateGrid(
      initial: initial,
      first: first,
      last: last,
      confirmLabel: confirmLabel,
      previousMonthLabel: previousMonthLabel,
      nextMonthLabel: nextMonthLabel,
      onConfirm: (date) => Navigator.of(sheetContext).pop(date),
    ),
  );
  if (anchor != null) {
    return Sheet.showAnchored<DateTime>(
      context,
      anchor: anchor,
      title: title,
      child: grid,
    );
  }
  return Sheet.show<DateTime>(context, title: title, child: grid);
}

DateTime _dayOf(DateTime value) => DateTime(value.year, value.month, value.day);

/// AppDateGrid — the month grid and confirm button inside
/// [showAppDateSheet].
class AppDateGrid extends StatefulWidget {
  const AppDateGrid({
    required this.initial,
    required this.first,
    required this.last,
    required this.confirmLabel,
    required this.previousMonthLabel,
    required this.nextMonthLabel,
    required this.onConfirm,
    super.key,
  });

  final DateTime initial;
  final DateTime first;
  final DateTime last;
  final String confirmLabel;
  final String previousMonthLabel;
  final String nextMonthLabel;
  final ValueChanged<DateTime> onConfirm;

  @override
  State<AppDateGrid> createState() => _AppDateGridState();
}

class _AppDateGridState extends State<AppDateGrid> {
  late DateTime _selected = _dayOf(widget.initial);
  late DateTime _month = DateTime(widget.initial.year, widget.initial.month);

  DateTime get _first => _dayOf(widget.first);
  DateTime get _last => _dayOf(widget.last);

  bool get _canGoBack => DateTime(
    _month.year,
    _month.month - 1,
  ).isAfter(DateTime(_first.year, _first.month - 1));
  bool get _canGoForward => DateTime(
    _month.year,
    _month.month + 1,
  ).isBefore(DateTime(_last.year, _last.month + 1));

  void _shift(int months) =>
      setState(() => _month = DateTime(_month.year, _month.month + months));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final today = _dayOf(DateTime.now());

    // Monday-first grid.
    final lead = DateTime(_month.year, _month.month).weekday - 1;
    final days = DateUtils.getDaysInMonth(_month.year, _month.month);
    final cellCount = ((lead + days + 6) ~/ 7) * 7;
    final weekdays = DateFormat.E().dateSymbols.NARROWWEEKDAYS;
    // intl lists Sunday first.
    final weekdayLabels = <String>[...weekdays.skip(1), weekdays.first];

    Widget cell(int index) {
      final day = index - lead + 1;
      if (day < 1 || day > days) return const SizedBox.shrink();
      final date = DateTime(_month.year, _month.month, day);
      final enabled = !date.isBefore(_first) && !date.isAfter(_last);
      final selected = date == _selected;
      final isToday = date == today;
      return AppPressable(
        onPressed: enabled ? () => setState(() => _selected = date) : null,
        selected: selected,
        semanticLabel: DateFormat.yMMMMd().format(date),
        excludeSemantics: true,
        builder: (context, state) => appDim(
          state,
          Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: <Widget>[
              Container(
                width: 40,
                height: 40,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: selected ? colors.accentDefault : null,
                  shape: BoxShape.circle,
                  border: isToday && !selected
                      ? Border.all(color: colors.accentDefault)
                      : null,
                ),
                child: Text(
                  '$day',
                  style: typography.body.copyWith(
                    color: selected ? colors.textOnAccent : colors.textPrimary,
                    fontFeatures: const <FontFeature>[
                      FontFeature.tabularFigures(),
                    ],
                  ),
                ),
              ),
              ...appControlOverlays(
                context,
                state,
                radius: BorderRadius.circular(AppRadiusTokens.xl),
              ),
            ],
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          children: <Widget>[
            AppIconButton(
              icon: LucideIcons.chevronLeft,
              semanticLabel: widget.previousMonthLabel,
              size: AppIconButtonSize.s,
              onPressed: _canGoBack ? () => _shift(-1) : null,
            ),
            Expanded(
              child: Text(
                DateFormat.yMMMM().format(_month),
                textAlign: TextAlign.center,
                style: typography.bodyStrong.copyWith(
                  color: colors.textPrimary,
                ),
              ),
            ),
            AppIconButton(
              icon: LucideIcons.chevronRight,
              semanticLabel: widget.nextMonthLabel,
              size: AppIconButtonSize.s,
              onPressed: _canGoForward ? () => _shift(1) : null,
            ),
          ],
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        Row(
          children: <Widget>[
            for (final label in weekdayLabels)
              Expanded(
                child: Center(
                  child: Text(
                    label,
                    style: typography.label.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpaceTokens.s4),
        for (var week = 0; week < cellCount ~/ 7; week++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s2),
            child: Row(
              children: <Widget>[
                for (var d = 0; d < 7; d++)
                  Expanded(child: Center(child: cell(week * 7 + d))),
              ],
            ),
          ),
        const SizedBox(height: AppSpaceTokens.s16),
        Button(
          label: widget.confirmLabel,
          expand: true,
          onPressed: () => widget.onConfirm(_selected),
        ),
      ],
    );
  }
}
