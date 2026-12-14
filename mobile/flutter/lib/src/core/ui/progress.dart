import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:material_ui/material_ui.dart';

/// AppProgressBar — the one linear progress bar: a pill track and fill;
/// indeterminate when [value] is null.
class AppProgressBar extends StatelessWidget {
  const AppProgressBar({
    this.value,
    this.height = 4,
    this.color,
    this.trackColor,
    super.key,
  });

  final double? value;
  final double height;
  final Color? color;
  final Color? trackColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    return ClipRRect(
      borderRadius: BorderRadius.circular(theme.extension<AppRadii>()!.full),
      child: LinearProgressIndicator(
        value: value,
        minHeight: height,
        // A plain pill track and fill: no gap before the track and no stop
        // dot at its end (the Material 3 default), which cut the loader bar
        // in two on the screens that use it.
        trackGap: 0,
        stopIndicatorRadius: 0,
        color: color ?? colors.accentDefault,
        backgroundColor: trackColor ?? colors.bgRaised,
      ),
    );
  }
}
