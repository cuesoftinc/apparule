import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// FollowChip — the one Follow control of every list, row and sheet: a 32 px
/// pill in a 44 px tall tap area. Follow is the filled accent pill with white
/// text; Following is the tinted pill (the quiet raised face) with primary
/// text, as on iPhone Instagram (blue Follow, grey Following).
class FollowChip extends StatelessWidget {
  const FollowChip({
    required this.label,
    required this.onPressed,
    this.following = false,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;

  /// The tinted Following face once the viewer already follows.
  final bool following;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final radius = BorderRadius.circular(context.appRadii.full);
    final fill = following
        ? (dark ? colors.bgRaised : colors.bgGround)
        : colors.accentDefault;
    final ink = following ? colors.textPrimary : colors.textOnAccent;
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
            padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
            alignment: Alignment.center,
            decoration: BoxDecoration(color: fill, borderRadius: radius),
            child: Text(
              label,
              maxLines: 1,
              style: context.appType.label.copyWith(color: ink),
            ),
          ),
        ),
      ),
    );
  }
}
