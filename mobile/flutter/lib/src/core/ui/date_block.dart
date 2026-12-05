import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// DateBlock — the Figma `Date Block` (282:1869): a 52 x 56 tile with the
/// month over the day number, the date lead of an event row.
class DateBlock extends StatelessWidget {
  const DateBlock({required this.month, required this.day, super.key});

  /// Short month in Title Case, such as `Dec`.
  final String month;
  final String day;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return Semantics(
      label: '$day $month',
      excludeSemantics: true,
      child: Container(
        width: 52,
        height: 56,
        decoration: BoxDecoration(
          color: colors.accentTint,
          borderRadius: BorderRadius.circular(context.appRadii.md),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Text(
              month.toUpperCase(),
              style: type.label.copyWith(color: colors.accentPressed),
            ),
            Text(day, style: type.heading.copyWith(color: colors.textPrimary)),
          ],
        ),
      ),
    );
  }
}
