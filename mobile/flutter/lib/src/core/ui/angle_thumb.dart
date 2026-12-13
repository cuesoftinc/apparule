import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:material_ui/material_ui.dart';

/// AppAngleThumb — the Figma `Angle Thumb` (139:1414): a 48 x 69 photo of one
/// capture angle on a hairline frame with its [label] ("Front", "Side",
/// "Back") beneath.
class AppAngleThumb extends StatelessWidget {
  const AppAngleThumb({required this.label, this.image, super.key});

  final String label;
  final ImageProvider? image;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final radius = BorderRadius.circular(radii.sm);

    return SizedBox(
      width: 48,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            height: 69,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: colors.bgRaised,
              borderRadius: radius,
              border: Border.all(color: colors.lineHairline),
              image: image == null
                  ? null
                  : DecorationImage(image: image!, fit: BoxFit.cover),
            ),
          ),
          const SizedBox(height: AppSpaceTokens.s4),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            style: typography.caption.copyWith(color: colors.textSecondary),
          ),
        ],
      ),
    );
  }
}
