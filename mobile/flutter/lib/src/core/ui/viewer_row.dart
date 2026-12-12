import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// ViewerRow — the Figma `Viewer Row` (276:1064): a 44 pt avatar, the name,
/// when they saw it, a violet heart when they reacted and a violet "Replied"
/// tag, over a hairline.
class ViewerRow extends StatelessWidget {
  const ViewerRow({
    required this.name,
    required this.image,
    required this.seenAgo,
    required this.onPressed,
    this.reaction,
    this.replied = false,
    this.repliedLabel,
    super.key,
  });

  final String name;
  final ImageProvider<Object>? image;
  final String seenAgo;
  final String? reaction;
  final bool replied;
  final String? repliedLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.circular(context.appRadii.md),
      semanticLabel: '$name, $seenAgo',
      builder: (context, state) => DecoratedBox(
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: colors.lineHairline)),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s10),
          child: Row(
            children: <Widget>[
              Avatar(name: name, image: image),
              const SizedBox(width: AppSpaceTokens.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.bodyStrong.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: AppSpaceTokens.s2),
                    Text(
                      seenAgo,
                      style: type.caption.copyWith(color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              if (replied) ...<Widget>[
                Container(
                  height: 20,
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpaceTokens.s8,
                  ),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: colors.accentTint,
                    borderRadius: BorderRadius.circular(context.appRadii.full),
                  ),
                  child: Text(
                    repliedLabel ?? context.l10n.uiBReplied,
                    style: type.label.copyWith(color: colors.accentPressed),
                  ),
                ),
                const SizedBox(width: AppSpaceTokens.s8),
              ],
              if (reaction != null)
                Icon(
                  AppIcons.heart,
                  size: AppIconTokens.sm,
                  color: colors.accentDefault,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
