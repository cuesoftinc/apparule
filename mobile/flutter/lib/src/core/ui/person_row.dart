import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/user_text.dart';
import 'package:material_ui/material_ui.dart';

/// PersonRow — the Figma `Person Row` (527:4010): a 64 px row with a 44 px
/// avatar, the name in the Name style over a Caption line, and a Follow
/// Chip that reads Follow and turns accent as Following. The row opens the
/// profile; the chip carries the follow change.
class PersonRow extends StatelessWidget {
  const PersonRow({
    required this.name,
    required this.followLabel,
    required this.followingLabel,
    this.meta,
    this.metaLines = 1,
    this.image,
    this.verified = false,
    this.following,
    this.onPressed,
    this.onFollowTap,
    this.platform,
    super.key,
  });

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

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.circular(context.appRadii.xs),
      semanticLabel: meta == null ? name : '$name, $meta',
      excludeSemantics: false,
      dim: false,
      // 68 high, taller where a larger text size needs it.
      builder: (context, state) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 68),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppLayoutTokens.pageMargin,
          ),
          child: Row(
            children: <Widget>[
              Avatar(
                name: name,
                image: image,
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
              if (following != null) ...<Widget>[
                const SizedBox(width: AppSpaceTokens.s12),
                AppChip(
                  label: following! ? followingLabel : followLabel,
                  selected: following!,
                  platform: platform,
                  onPressed: onFollowTap,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
