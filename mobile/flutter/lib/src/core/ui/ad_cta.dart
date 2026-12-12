import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Ad CTA` Placement axis (277:1043).
enum AdCtaPlacement { feed, story }

/// AdCta — the Figma `Ad CTA` set (277:1043): the call to action under a
/// sponsored photo or Reel (Shop the Look, Learn More, Book Now). Feed is
/// a 44 px row with a hairline under it; Story is a pill over the media.
class AdCta extends StatelessWidget {
  const AdCta({
    required this.label,
    required this.onPressed,
    this.placement = AdCtaPlacement.feed,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final AdCtaPlacement placement;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final story = placement == AdCtaPlacement.story;
    final radius = story
        ? BorderRadius.circular(context.appRadii.full)
        : BorderRadius.zero;
    return AppTapArea(
      onPressed: onPressed,
      radius: radius,
      semanticLabel: label,
      builder: (context, state) => Container(
        height: 44,
        padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
        decoration: story
            ? BoxDecoration(color: colors.textOnMedia, borderRadius: radius)
            : BoxDecoration(
                border: Border(bottom: BorderSide(color: colors.lineHairline)),
              ),
        child: Row(
          mainAxisSize: story ? MainAxisSize.min : MainAxisSize.max,
          children: <Widget>[
            if (story)
              Text(
                label,
                style: context.appType.button.copyWith(
                  color: AppFixedColors.darkInk,
                ),
              )
            else
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.appType.button.copyWith(
                    color: colors.textPrimary,
                  ),
                ),
              ),
            const SizedBox(width: AppSpaceTokens.s8),
            Icon(
              AppIcons.chevronRight,
              size: AppIconTokens.small,
              color: story ? AppFixedColors.darkInk : colors.accentPressed,
            ),
          ],
        ),
      ),
    );
  }
}
