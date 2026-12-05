import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Look Tag Chip` Kind axis (276:1098).
enum LookTagKind { look, follow }

/// LookTagChip — the Figma `Look Tag Chip` set (276:1098), a media pill
/// over a story, reel or live frame. Look: a shirt glyph, "Name · price"
/// (price through `formatMoney`, passed in) and a chevron. Follow: an
/// outlined "Follow" pill. `onPressed == null` is Disabled.
class LookTagChip extends StatelessWidget {
  const LookTagChip({
    required this.label,
    required this.onPressed,
    this.kind = LookTagKind.look,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final LookTagKind kind;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final look = kind == LookTagKind.look;
    final radius = BorderRadius.circular(context.appRadii.full);
    return AppTapArea(
      onPressed: onPressed,
      radius: radius,
      semanticLabel: label,
      hoverColor: colors.overlayHover,
      builder: (context, state) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s12),
            decoration: BoxDecoration(
              color: look ? colors.mediaPill : null,
              borderRadius: radius,
              border: look ? null : Border.all(color: colors.textOnMedia),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (look) ...<Widget>[
                  Icon(AppIcons.tryOn, size: 16, color: colors.textOnMedia),
                  const SizedBox(width: AppSpaceTokens.s6),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.label.copyWith(color: colors.textOnMedia),
                  ),
                ),
                if (look) ...<Widget>[
                  const SizedBox(width: AppSpaceTokens.s4),
                  Icon(
                    AppIcons.chevronRight,
                    size: 16,
                    color: colors.textOnMedia,
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
