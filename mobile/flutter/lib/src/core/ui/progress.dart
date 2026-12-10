import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:material_ui/material_ui.dart';

/// AppSpinner — the one busy ring. Accent unless [color] names another.
class AppSpinner extends StatelessWidget {
  const AppSpinner({
    this.size = 24,
    this.strokeWidth = 2.5,
    this.color,
    super.key,
  });

  final double size;
  final double strokeWidth;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    return SizedBox.square(
      dimension: size,
      child: CircularProgressIndicator(
        strokeWidth: strokeWidth,
        color: color ?? colors.accentDefault,
      ),
    );
  }
}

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
      borderRadius: BorderRadius.circular(
        theme.extension<AppRadii>()!.full,
      ),
      child: LinearProgressIndicator(
        value: value,
        minHeight: height,
        color: color ?? colors.accentDefault,
        backgroundColor: trackColor ?? colors.bgRaised,
      ),
    );
  }
}
