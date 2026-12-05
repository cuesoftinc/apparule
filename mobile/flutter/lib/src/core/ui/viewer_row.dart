import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// ViewerRow — the Figma `Viewer Row` (276:1064): a 36 pt avatar, the name,
/// when they saw it, their reaction and a violet "Replied" tag.
class ViewerRow extends StatelessWidget {
  const ViewerRow({
    required this.name,
    required this.image,
    required this.seenAgo,
    required this.onPressed,
    this.reaction,
    this.replied = false,
    this.repliedLabel = 'Replied',
    super.key,
  });

  final String name;
  final ImageProvider<Object>? image;
  final String seenAgo;
  final String? reaction;
  final bool replied;
  final String repliedLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.circular(context.appRadii.md),
      semanticLabel: '$name, $seenAgo',
      builder: (context, state) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 65),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s12),
          child: Row(
            children: <Widget>[
              Avatar(name: name, size: AvatarSize.s32, image: image),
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
                    repliedLabel,
                    style: type.label.copyWith(color: colors.accentPressed),
                  ),
                ),
                const SizedBox(width: AppSpaceTokens.s8),
              ],
              if (reaction != null)
                Text(reaction!, style: const TextStyle(fontSize: 20)),
            ],
          ),
        ),
      ),
    );
  }
}
