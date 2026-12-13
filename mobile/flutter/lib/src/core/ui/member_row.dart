import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/user_text.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Member Row` trailing control (278:1507).
enum MemberTrailing { none, check, remove }

/// MemberRow — the Figma `Member Row` (278:1507): a 44 px avatar, name and
/// handle, and a trailing check (picking people for a group) or remove.
/// Each person appears once in a list.
class MemberRow extends StatelessWidget {
  const MemberRow({
    required this.name,
    required this.handle,
    required this.image,
    required this.onPressed,
    this.trailing = MemberTrailing.none,
    this.selected = false,
    super.key,
  });

  final String name;
  final String handle;
  final ImageProvider<Object>? image;
  final MemberTrailing trailing;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.circular(context.appRadii.md),
      semanticLabel: '$name, $handle',
      selected: trailing == MemberTrailing.check ? selected : null,
      builder: (context, state) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppLayoutTokens.pageMargin,
            vertical: AppSpaceTokens.s8,
          ),
          child: Row(
            children: <Widget>[
              Avatar(name: name, image: image),
              const SizedBox(width: AppLayoutTokens.itemGap),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    UserText(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.bodyStrong.copyWith(
                        color: colors.textPrimary,
                      ),
                    ),
                    Text(
                      handle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: type.caption.copyWith(color: colors.textSecondary),
                    ),
                  ],
                ),
              ),
              if (trailing == MemberTrailing.check)
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: selected ? colors.accentDefault : null,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: selected
                          ? colors.accentDefault
                          : colors.lineStrong,
                      width: 1.5,
                    ),
                  ),
                  child: selected
                      ? Icon(
                          AppIcons.check,
                          size: AppIconTokens.tiny,
                          color: colors.textOnAccent,
                        )
                      : null,
                ),
              if (trailing == MemberTrailing.remove)
                Icon(
                  AppIcons.close,
                  size: AppIconTokens.sm,
                  color: colors.textSecondary,
                ),
            ],
          ),
        ),
      ),
    );
  }
}
