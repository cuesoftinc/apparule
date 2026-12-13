import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/feed_post.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_text_line.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// FeedPostSkeleton — a `FeedPost` before it loads: the 52 high header (the
/// 40 ring box with its 32 photo, two lines, the 44 menu), the 4:5 photo, the
/// 44 action row, the price line, two caption lines, the comments line and
/// the age line with its 28 below, each where the loaded card lands it.
class FeedPostSkeleton extends StatelessWidget {
  const FeedPostSkeleton({this.part = FeedPostPart.full, super.key});

  /// Which part of the card loads: all of it, only the photo, or everything
  /// but the photo (the iPad post splits it).
  final FeedPostPart part;

  static const double _margin = AppSpaceTokens.s16;

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    final showMedia = part != FeedPostPart.details;
    final showDetails = part != FeedPostPart.media;
    return ExcludeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (showDetails)
            Padding(
              padding: const EdgeInsetsDirectional.only(
                start: _margin - AppSpaceTokens.s2,
                end: AppSpaceTokens.s4,
                top: AppSpaceTokens.s4,
                bottom: AppSpaceTokens.s4,
              ),
              child: Row(
                children: <Widget>[
                  const SizedBox.square(
                    dimension: 40,
                    child: Center(
                      child: Skeleton.block(width: 32, height: 32, round: true),
                    ),
                  ),
                  const SizedBox(width: AppSpaceTokens.s8),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        SkeletonTextLine(style: type.name, width: 120),
                        SkeletonTextLine(style: type.micro12, width: 80),
                      ],
                    ),
                  ),
                  const SizedBox.square(dimension: AppLayoutTokens.touchTarget),
                ],
              ),
            ),
          if (showMedia) const Skeleton(kind: SkeletonKind.photo),
          if (showDetails) ...<Widget>[
            const Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpaceTokens.s4,
                AppSpaceTokens.s2,
                AppSpaceTokens.s4,
                0,
              ),
              child: SizedBox(
                height: AppLayoutTokens.touchTarget,
                child: Row(
                  children: <Widget>[
                    SizedBox(width: AppSpaceTokens.s10),
                    Skeleton.block(width: 24, height: 24, round: true),
                    SizedBox(width: AppSpaceTokens.s24),
                    Skeleton.block(width: 24, height: 24, round: true),
                    SizedBox(width: AppSpaceTokens.s24),
                    Skeleton.block(width: 24, height: 24, round: true),
                    SizedBox(width: AppSpaceTokens.s24),
                    Skeleton.block(width: 24, height: 24, round: true),
                    Spacer(),
                    Skeleton.block(width: 24, height: 24, round: true),
                    SizedBox(width: AppSpaceTokens.s10),
                  ],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                _margin,
                AppSpaceTokens.s4,
                _margin,
                AppSpaceTokens.s8,
              ),
              child: SkeletonTextLine(style: type.price, width: 80),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: _margin),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  SkeletonTextLine(style: type.body),
                  SkeletonTextLine(style: type.body, width: 200),
                ],
              ),
            ),
            const SizedBox(
              height: AppLayoutTokens.touchTarget,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: _margin),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Skeleton.block(width: 140, height: 12),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                _margin,
                0,
                _margin,
                AppSpaceTokens.s28,
              ),
              child: SkeletonTextLine(style: type.micro12, width: 60),
            ),
          ],
        ],
      ),
    );
  }
}
