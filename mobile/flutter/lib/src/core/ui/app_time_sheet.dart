import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/format_locale.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// AppTimeOption — the Figma `Time Option` (284:2013): one selectable time
/// such as `7:00 PM` in the Time Picker grid. Never a native time picker.
class AppTimeOption extends StatelessWidget {
  const AppTimeOption({
    required this.label,
    required this.selected,
    required this.onPressed,
    super.key,
  });

  final String label;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final radius = BorderRadius.circular(context.appRadii.md);
    return AppTapArea(
      onPressed: onPressed,
      radius: radius,
      semanticLabel: label,
      selected: selected,
      builder: (context, state) => Container(
        height: 44,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: selected ? colors.accentDefault : colors.bgSurface,
          borderRadius: radius,
          border: Border.all(
            color: selected ? colors.accentDefault : colors.lineStrong,
          ),
        ),
        child: Text(
          label,
          style: context.appType.bodyStrong.copyWith(
            color: selected ? colors.textOnAccent : colors.textPrimary,
          ),
        ),
      ),
    );
  }
}

/// AppTimeSheet — the Figma `Time Picker` (284:3323): a designed sheet body
/// with a grid of [AppTimeOption]s in [stepMinutes] steps between [first]
/// and [last], and a confirm button. The caller formats labels with
/// [formatTime] so `7:00 PM` reads the same everywhere.
class AppTimeSheet extends StatefulWidget {
  const AppTimeSheet({
    required this.initial,
    required this.confirmLabel,
    required this.onConfirm,
    this.first = const TimeOfDay(hour: 6, minute: 0),
    this.last = const TimeOfDay(hour: 23, minute: 30),
    this.stepMinutes = 30,
    super.key,
  });

  final TimeOfDay initial;
  final TimeOfDay first;
  final TimeOfDay last;
  final int stepMinutes;
  final String confirmLabel;
  final ValueChanged<TimeOfDay> onConfirm;

  /// `7:00 PM`.
  static String formatTime(TimeOfDay time) {
    final hour = time.hourOfPeriod == 0 ? 12 : time.hourOfPeriod;
    final minute = time.minute.toString().padLeft(2, '0');
    final pm = time.period == DayPeriod.pm;
    final period = FormatLocale.dated(
      (tag) => DateFormat('a', tag).format(DateTime(2000, 1, 1, pm ? 12 : 0)),
      () => pm ? 'PM' : 'AM',
    );
    return '$hour:$minute $period';
  }

  @override
  State<AppTimeSheet> createState() => _AppTimeSheetState();
}

class _AppTimeSheetState extends State<AppTimeSheet> {
  late TimeOfDay _selected = widget.initial;

  List<TimeOfDay> get _options {
    final out = <TimeOfDay>[];
    var minutes = widget.first.hour * 60 + widget.first.minute;
    final end = widget.last.hour * 60 + widget.last.minute;
    while (minutes <= end) {
      out.add(TimeOfDay(hour: minutes ~/ 60, minute: minutes % 60));
      minutes += widget.stepMinutes;
    }
    return out;
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(AppSpaceTokens.s16),
            child: Wrap(
              spacing: AppSpaceTokens.s8,
              runSpacing: AppSpaceTokens.s8,
              children: <Widget>[
                for (final option in _options)
                  SizedBox(
                    width: 100,
                    child: AppTimeOption(
                      label: AppTimeSheet.formatTime(option),
                      selected: option == _selected,
                      onPressed: () => setState(() => _selected = option),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(AppSpaceTokens.s16),
          child: Button(
            label: widget.confirmLabel,
            onPressed: () => widget.onConfirm(_selected),
            expand: true,
          ),
        ),
      ],
    );
  }
}
