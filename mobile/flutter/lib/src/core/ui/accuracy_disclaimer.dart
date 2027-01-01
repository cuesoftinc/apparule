import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:material_ui/material_ui.dart';

/// AccuracyDisclaimer — the one "measurements are estimates" line shown
/// wherever measurements render: capture results, the vault and an order
/// snapshot; web sibling `AccuracyDisclaimer.tsx`.
class AccuracyDisclaimer extends StatelessWidget {
  const AccuracyDisclaimer({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    return Text(
      context.l10n.measureAccuracyDisclaimer,
      style: typography.caption.copyWith(color: colors.textSecondary),
    );
  }
}

/// Explains the mark on a value a photo reads less well, once for a list; web
/// sibling `LessCertainNote`. [confirm]: the tailor must ask before cutting.
class LessCertainNote extends StatelessWidget {
  const LessCertainNote({this.confirm = false, super.key});

  final bool confirm;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final line = confirm
        ? l10n.measureConfirmBeforeCut
        : l10n.measureLessCertain;
    return Text(
      '* $line',
      style: typography.caption.copyWith(color: colors.textPrimary),
    );
  }
}

/// Stands above values read from photos (capture results, the vault, an order
/// snapshot), so nobody cuts cloth on them unchecked; web sibling
/// `PhotoEstimateNote`.
class PhotoEstimateNote extends StatelessWidget {
  const PhotoEstimateNote({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    return Text(
      context.l10n.measurePhotoEstimate,
      style: typography.caption.copyWith(color: colors.textPrimary),
    );
  }
}
