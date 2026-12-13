import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/ui/skeleton_text_line.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// SectionHeadSkeleton — an `AppSectionHead` before it loads: the 48 high
/// row with the title line on the page margin.
class SectionHeadSkeleton extends StatelessWidget {
  const SectionHeadSkeleton({
    this.inset = AppLayoutTokens.pageMargin,
    super.key,
  });

  /// The row's side padding, as the loaded head's.
  final double inset;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 48),
        child: Padding(
          padding: EdgeInsetsDirectional.symmetric(horizontal: inset),
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: SkeletonTextLine(
              style: context.appType.bodyStrong,
              width: 140,
            ),
          ),
        ),
      ),
    );
  }
}
