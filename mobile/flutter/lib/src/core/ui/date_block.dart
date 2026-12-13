import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// DateBlock — the Figma `Date Block` (282:1869): a 52 x 56 block with the
/// month over the day number, no fill, the date lead of an event row. The
/// block grows with the text size so large text never spills out of it.
class DateBlock extends StatelessWidget {
  const DateBlock({required this.month, required this.day, super.key});

  /// Short month in Title Case, such as `Dec`.
  final String month;
  final String day;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final scale = MediaQuery.textScalerOf(context);
    return Semantics(
      label: '$day $month',
      excludeSemantics: true,
      child: SizedBox(
        width: scale.scale(52),
        height: scale.scale(56),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Text(
              month.toUpperCase(),
              style: type.label.copyWith(color: colors.textSecondary),
            ),
            Text(day, style: type.heading.copyWith(color: colors.textPrimary)),
          ],
        ),
      ),
    );
  }
}
