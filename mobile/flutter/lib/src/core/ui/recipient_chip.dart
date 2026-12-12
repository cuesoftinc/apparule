import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// RecipientChip — the Figma `Recipient Chip` (278:1536): a removable
/// person pill in the New Message and New Group recipient field.
class RecipientChip extends StatelessWidget {
  const RecipientChip({
    required this.name,
    required this.image,
    required this.onRemove,
    this.removeLabel,
    super.key,
  });

  final String name;
  final ImageProvider<Object>? image;
  final VoidCallback? onRemove;
  final String? removeLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final radius = BorderRadius.circular(context.appRadii.full);
    return AppTapArea(
      onPressed: onRemove,
      radius: radius,
      semanticLabel: '${removeLabel ?? context.l10n.uiARemove} $name',
      builder: (context, state) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Container(
            height: 32,
            padding: const EdgeInsetsDirectional.only(
              start: AppSpaceTokens.s4,
              end: AppSpaceTokens.s8,
            ),
            decoration: BoxDecoration(
              color: colors.accentTint,
              borderRadius: radius,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Avatar(name: name, size: AvatarSize.xs, image: image),
                const SizedBox(width: AppSpaceTokens.s6),
                Flexible(
                  child: Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: context.appType.label.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                ),
                const SizedBox(width: AppSpaceTokens.s6),
                Icon(
                  AppIcons.close,
                  size: AppIconTokens.small,
                  color: colors.textPrimary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
