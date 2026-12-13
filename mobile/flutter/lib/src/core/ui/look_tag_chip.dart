import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/media_pill.dart';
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
    if (look) {
      return AppMediaPill(
        label: label,
        icon: AppIcons.tryOn,
        trailingIcon: AppIcons.chevronRight,
        size: AppPillSize.lg,
        onPressed: onPressed,
      );
    }
    final radius = BorderRadius.circular(context.appRadii.full);
    final shadow = <Shadow>[
      Shadow(
        color: colors.overlayShadow,
        offset: const Offset(0, 1),
        blurRadius: 3,
      ),
    ];
    return AppTapArea(
      onPressed: onPressed,
      radius: radius,
      semanticLabel: label,
      hoverColor: colors.overlayHover,
      builder: (context, state) => ConstrainedBox(
        constraints: const BoxConstraints(
          minWidth: AppLayoutTokens.touchTarget,
          minHeight: AppLayoutTokens.touchTarget,
        ),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Container(
            height: look ? 36 : 32,
            padding: EdgeInsets.symmetric(
              horizontal: look ? AppSpaceTokens.s12 : AppSpaceTokens.s16,
            ),
            decoration: BoxDecoration(
              color: look ? colors.mediaPill : null,
              borderRadius: radius,
              border: Border.all(
                color: look ? colors.glassRim : colors.textOnMedia,
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                if (look) ...<Widget>[
                  Icon(
                    AppIcons.tryOn,
                    size: AppIconTokens.small,
                    color: colors.textOnMedia,
                  ),
                  const SizedBox(width: AppSpaceTokens.s8),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.label.copyWith(
                      color: colors.textOnMedia,
                      shadows: shadow,
                    ),
                  ),
                ),
                if (look) ...<Widget>[
                  const SizedBox(width: AppSpaceTokens.s8),
                  Icon(
                    AppIcons.chevronRight,
                    size: AppIconTokens.tiny,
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
