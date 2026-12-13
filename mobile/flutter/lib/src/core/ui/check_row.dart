import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Check Row` status axis.
enum AppCheckStatus { passed, fix }

/// AppCheckRow — the Figma `Check Row` set (16:95): one photo-check result.
/// Passed is a green tick and a title; Fix is an orange alert, a title and
/// the guidance [detail] line. [trailing] is the right-hand caption (for
/// example "Both photos" or "Side photo").
class AppCheckRow extends StatelessWidget {
  const AppCheckRow({
    required this.title,
    required this.trailing,
    this.status = AppCheckStatus.passed,
    this.detail,
    super.key,
  });

  final String title;
  final String trailing;
  final AppCheckStatus status;

  /// Guidance line, shown for [AppCheckStatus.fix].
  final String? detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final fix = status == AppCheckStatus.fix;

    return DecoratedBox(
      decoration: BoxDecoration(
        border: rowHairline(colors, top: true),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: fix ? colors.stateTightTint : colors.stateFitsTint,
                borderRadius: BorderRadius.circular(radii.full),
              ),
              child: Icon(
                fix ? AppIcons.alertCircle : AppIcons.check,
                size: AppIconTokens.tiny,
                color: fix ? colors.stateTight : colors.stateFits,
              ),
            ),
            const SizedBox(width: AppSpaceTokens.s12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    title,
                    style: typography.bodyStrong.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  if (fix && detail != null) ...<Widget>[
                    const SizedBox(height: AppSpaceTokens.s2),
                    Text(
                      detail!,
                      style: typography.caption.copyWith(
                        color: colors.textSecondary,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: AppSpaceTokens.s12),
            Text(
              trailing,
              style: typography.caption.copyWith(color: colors.textSecondary),
            ),
          ],
        ),
      ),
    );
  }
}
