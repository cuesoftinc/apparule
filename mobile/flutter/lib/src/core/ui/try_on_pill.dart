import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// TryOnPill — the Try On pill over a Reel, beside the look tag: the same
/// media pill as `LookTagChip`, a Try On glyph and the label. Shown only
/// where the post's 3D garment is ready.
class TryOnPill extends StatelessWidget {
  const TryOnPill({required this.label, required this.onPressed, super.key});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final radius = BorderRadius.circular(context.appRadii.full);
    return AppTapArea(
      onPressed: onPressed,
      radius: radius,
      semanticLabel: label,
      hoverColor: colors.overlayHover,
      builder: (context, state) => ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s12),
            decoration: BoxDecoration(
              color: colors.mediaPill,
              borderRadius: radius,
              border: Border.all(color: colors.glassRim),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Icon(
                  AppIcons.tryOn,
                  size: AppIconTokens.small,
                  color: colors.textOnMedia,
                ),
                const SizedBox(width: AppSpaceTokens.s8),
                Text(
                  label,
                  maxLines: 1,
                  style: type.label.copyWith(
                    color: colors.textOnMedia,
                    shadows: <Shadow>[
                      Shadow(
                        color: colors.overlayShadow,
                        offset: const Offset(0, 1),
                        blurRadius: 3,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
