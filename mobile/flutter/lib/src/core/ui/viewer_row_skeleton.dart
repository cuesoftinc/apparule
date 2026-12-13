import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_text_line.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// ViewerRowSkeleton — one `ViewerRow` before it loads: the 44 avatar, the
/// name and seen-ago lines on the row's 10 padding, and its hairline.
class ViewerRowSkeleton extends StatelessWidget {
  const ViewerRowSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: context.appColors.lineHairline),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s10),
          child: Row(
            children: <Widget>[
              const Skeleton(kind: SkeletonKind.avatar),
              const SizedBox(width: AppSpaceTokens.s12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    SkeletonTextLine(style: type.bodyStrong, width: 120),
                    const SizedBox(height: AppSpaceTokens.s2),
                    SkeletonTextLine(style: type.caption, width: 80),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
