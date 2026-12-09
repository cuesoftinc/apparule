import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// AppTip — the Figma `Tip` (26:292): an accent step [number] and a [text]
/// line, for example `1` and "Stand 2–3 m away".
class AppTip extends StatelessWidget {
  const AppTip({required this.number, required this.text, super.key});

  final String number;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          number,
          style: typography.bodyStrong.copyWith(color: colors.accentPressed),
        ),
        const SizedBox(width: AppSpaceTokens.s8),
        Flexible(
          child: Text(
            text,
            style: typography.body.copyWith(color: colors.textPrimary),
          ),
        ),
      ],
    );
  }
}
