import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/follow_chip.dart';
import 'package:apparule/src/core/ui/morph_swap.dart';
import 'package:apparule/src/core/ui/trailing_cap.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/user_text.dart';
import 'package:material_ui/material_ui.dart';

/// PersonRow — the Figma `Person Row` (527:4010): a 64 px row with a 44 px
/// avatar, the name in the Name style over a Caption line, and a Follow
/// Chip: the filled Follow, the tinted Following. The row opens the
/// profile; the chip carries the follow change. The one person row: any
/// other trailing control (a check, a remove, a tag) goes in [trailing],
/// and [divider] draws the hairline under a row in a sheet.
class PersonRow extends StatelessWidget {
  const PersonRow({
    required this.name,
    this.followLabel = '',
    this.followingLabel = '',
    this.meta,
    this.metaLines = 1,
    this.image,
    this.verified = false,
    this.following,
    this.onPressed,
    this.onFollowTap,
    this.platform,
    this.avatarSize = AvatarSize.s44,
    this.trailing,
    this.selected,
    this.divider = false,
    this.horizontalInset = AppLayoutTokens.pageMargin,
    super.key,
  }) : assert(
         following == null || (followLabel != '' && followingLabel != ''),
         'a follow chip needs both labels',
       );

  final String name;
  final String? meta;

  /// The lines the caption may take before it ends in an ellipsis.
  final int metaLines;
  final ImageProvider<Object>? image;
  final bool verified;

  /// Null draws no chip; true is the Following chip, false the Follow chip.
  final bool? following;
  final String followLabel;
  final String followingLabel;
  final VoidCallback? onPressed;
  final VoidCallback? onFollowTap;
  final AppPlatform? platform;
  final AvatarSize avatarSize;

  /// Any trailing control; it replaces the Follow chip when set.
  final Widget? trailing;

  /// Non-null marks the row as a pick that is on or off.
  final bool? selected;

  /// A hairline under the row.
  final bool divider;

  /// The side inset: the page margin, or 0 inside a sheet that pads itself.
  final double horizontalInset;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.circular(context.appRadii.xs),
      semanticLabel: meta == null ? name : '$name, $meta',
      excludeSemantics: false,
      selected: selected,
      dim: false,
      // 68 high, taller where a larger text size needs it.
      builder: (context, state) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 68),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: divider
                ? Border(bottom: BorderSide(color: colors.lineHairline))
                : null,
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(horizontal: horizontalInset),
            child: Row(
              children: <Widget>[
                Avatar(
                  name: name,
                  image: image,
                  size: avatarSize,
                  hairline: true,
                  badge: verified
                      ? AvatarBadge.designerVerified
                      : AvatarBadge.none,
                ),
                const SizedBox(width: AppSpaceTokens.s16),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      UserText(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.name.copyWith(color: colors.textPrimary),
                      ),
                      if (meta case final meta?) ...<Widget>[
                        const SizedBox(height: AppSpaceTokens.s2),
                        Text(
                          meta,
                          maxLines: metaLines,
                          overflow: TextOverflow.ellipsis,
                          style: type.caption.copyWith(
                            color: colors.textSecondary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) ...<Widget>[
                  const SizedBox(width: AppSpaceTokens.s12),
                  trailing!,
                ] else if (following != null) ...<Widget>[
                  const SizedBox(width: AppSpaceTokens.s12),
                  AppTrailingCap(
                    child: MorphSwap(
                      child: FollowChip(
                        key: ValueKey<bool>(following!),
                        label: following! ? followingLabel : followLabel,
                        following: following!,
                        onPressed: onFollowTap,
                      ),
                    ),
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

/// The trailing pick circle of a [PersonRow] chosen from a list: an empty
/// ring, or the accent disc with a check.
class PersonCheck extends StatelessWidget {
  const PersonCheck({required this.selected, super.key});

  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Container(
      width: 24,
      height: 24,
      decoration: BoxDecoration(
        color: selected ? colors.accentDefault : null,
        shape: BoxShape.circle,
        border: Border.all(
          color: selected ? colors.accentDefault : colors.lineStrong,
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
    );
  }
}
