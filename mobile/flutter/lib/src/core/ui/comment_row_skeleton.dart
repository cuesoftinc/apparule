import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_text_line.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// CommentRowSkeleton — one `CommentRow` before it loads: the 44 ring, the
/// name line, two body lines, the 44 Reply target and the like disc, on the
/// loaded row's own padding so nothing moves when comments arrive.
class CommentRowSkeleton extends StatelessWidget {
  const CommentRowSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(
          AppLayoutTokens.pageMargin,
          AppSpaceTokens.s8,
          AppSpaceTokens.s10,
          AppSpaceTokens.s8,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            const Skeleton(kind: SkeletonKind.avatar),
            const SizedBox(width: AppLayoutTokens.itemGap),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(top: AppSpaceTokens.s10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    SkeletonTextLine(style: type.name, width: 96),
                    SkeletonTextLine(style: type.body),
                    const SizedBox(
                      height: AppLayoutTokens.touchTarget,
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Skeleton.block(width: 40, height: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox.square(
              dimension: AppLayoutTokens.touchTarget,
              child: Center(
                child: Skeleton.block(width: 24, height: 24, round: true),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
