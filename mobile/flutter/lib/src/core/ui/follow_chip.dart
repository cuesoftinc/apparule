import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// FollowChip — the Figma `Follow Chip` (486:2612): a 32 px pill with a
/// hairline edge and a Label, in a 44 px tall tap area.
class FollowChip extends StatelessWidget {
  const FollowChip({
    required this.label,
    required this.onPressed,
    this.following = false,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;

  /// Quiet ink once the viewer already follows.
  final bool following;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final radius = BorderRadius.circular(context.appRadii.full);
    return AppTapArea(
      onPressed: onPressed,
      radius: radius,
      semanticLabel: label,
      builder: (context, state) => ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        child: Center(
          widthFactor: 1,
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(color: colors.lineHairline),
            ),
            child: Text(
              label,
              maxLines: 1,
              style: context.appType.label.copyWith(
                color: following ? colors.textSecondary : colors.textPrimary,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
