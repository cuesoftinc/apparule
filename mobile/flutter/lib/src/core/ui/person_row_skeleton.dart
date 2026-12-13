import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// PersonRowSkeleton — one `PersonRow` before it loads: the 64 high row on
/// the page margin, the 44 avatar, the name and caption lines and (when
/// [chip]) the 32 high Follow chip, where the loaded row lands them.
class PersonRowSkeleton extends StatelessWidget {
  const PersonRowSkeleton({
    this.chip = true,
    this.meta = true,
    this.trailing,
    this.divider = false,
    super.key,
  });

  /// The row carries a Follow chip.
  final bool chip;

  /// The row carries a caption line under the name.
  final bool meta;

  /// The bones of a trailing control other than the Follow chip.
  final Widget? trailing;

  /// The hairline under the row.
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return ExcludeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 64),
        child: DecoratedBox(
          decoration: BoxDecoration(
            border: divider ? rowHairline(context.appColors) : null,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppLayoutTokens.pageMargin,
            ),
            child: Row(
              children: <Widget>[
                const Skeleton(kind: SkeletonKind.avatar),
                const SizedBox(width: AppSpaceTokens.s12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      SkeletonText(style: type.name, width: 130),
                      if (meta) ...<Widget>[
                        const SizedBox(height: AppSpaceTokens.s2),
                        SkeletonText(style: type.caption, width: 90),
                      ],
                    ],
                  ),
                ),
                if (trailing != null) ...<Widget>[
                  const SizedBox(width: AppSpaceTokens.s12),
                  trailing!,
                ] else if (chip) ...<Widget>[
                  const SizedBox(width: AppSpaceTokens.s12),
                  const SizedBox(
                    height: AppLayoutTokens.touchTarget,
                    child: Center(
                      child: Skeleton.block(
                        width: 72,
                        height: 32,
                        round: true,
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
