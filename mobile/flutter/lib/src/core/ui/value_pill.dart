import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// AppValuePill — the Figma `Value Pill` (Measure redesign): a small pill that
/// names a measurement and its value, sitting on the end of its ring on the
/// body. Selected is the accent wash with a 1.5 accent edge; otherwise the
/// surface with a hairline. Tapping it selects the measurement.
class AppValuePill extends StatelessWidget {
  const AppValuePill({
    required this.label,
    required this.value,
    this.selected = false,
    this.onPressed,
    super.key,
  });

  final String label;

  /// For example `30.9 in`.
  final String value;
  final bool selected;

  /// Selects the measurement; the pill is display only when null.
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final radius = BorderRadius.circular(14);
    final pill = DecoratedBox(
      decoration: BoxDecoration(
        color: selected ? colors.accentWash : colors.bgSurface,
        borderRadius: radius,
        border: Border.all(
          color: selected ? colors.accentDefault : colors.lineHairline,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: Padding(
        padding: EdgeInsets.symmetric(
          horizontal: selected ? 10 : 11,
          vertical: selected ? 5 : 5.5,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpaceTokens.s6,
          children: <Widget>[
            Text(
              label,
              maxLines: 1,
              style: type.caption.copyWith(color: colors.textSecondary),
            ),
            Text(
              value,
              maxLines: 1,
              style: type.label.copyWith(color: colors.textPrimary),
            ),
          ],
        ),
      ),
    );
    final press = onPressed;
    if (press == null) return pill;
    return AppPressable(
      onPressed: press,
      semanticLabel: '$label $value',
      excludeSemantics: true,
      selected: selected,
      builder: (context, state) => Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          pill,
          ...appControlOverlays(context, state, radius: radius),
        ],
      ),
    );
  }
}
