import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_parts.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Skeleton Row` Kind axis (529:3953): one loading layout per
/// loaded layout, so Loading mirrors what it becomes (MI-19).
enum SkeletonRowKind {
  conversation,
  notification,
  bubbleReceived,
  bubbleSent,
  orderCard,
  feedPost,
  reason,
  campaign,
  person,
}

/// SkeletonRow — the Figma `Skeleton Row` set (529:3953), nine layouts built
/// from [Skeleton] primitives. Nothing here is announced.
class SkeletonRow extends StatelessWidget {
  const SkeletonRow({required this.kind, super.key});

  final SkeletonRowKind kind;

  static const Widget _line = Skeleton();

  Widget _lines({double first = 120, double second = 200}) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    mainAxisAlignment: MainAxisAlignment.center,
    children: <Widget>[
      SizedBox(width: first, child: _line),
      const SizedBox(height: AppSpaceTokens.s8),
      SizedBox(width: second, child: _line),
    ],
  );

  @override
  Widget build(BuildContext context) {
    // A phone's rows sit on the 20 page margin; in an iPad pane the pane's
    // own edge keeps the 16 its bones were drawn with.
    final side = context.windowClass.isCompact
        ? AppLayoutTokens.pageMargin
        : AppSpaceTokens.s16;
    final pad = EdgeInsets.symmetric(
      horizontal: side,
      vertical: AppSpaceTokens.s8,
    );
    switch (kind) {
      case SkeletonRowKind.conversation:
        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: side,
            vertical: AppLayoutTokens.itemGap,
          ),
          child: SizedBox(
            height: 56,
            child: Row(
              children: <Widget>[
                const SizedBox.square(
                  dimension: 56,
                  child: ClipOval(child: Skeleton(kind: SkeletonKind.media)),
                ),
                const SizedBox(width: AppSpaceTokens.s16),
                Expanded(child: _lines()),
              ],
            ),
          ),
        );
      case SkeletonRowKind.notification:
        return Padding(
          padding: EdgeInsets.symmetric(
            horizontal: side,
            vertical: AppLayoutTokens.itemGap,
          ),
          child: Row(
            children: <Widget>[
              const Skeleton.block(width: 44, height: 44, round: true),
              const SizedBox(width: AppSpaceTokens.s16),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpaceTokens.s8,
                  children: <Widget>[
                    Skeleton.block(width: 200, height: 12),
                    Skeleton.block(width: 120, height: 12),
                  ],
                ),
              ),
              const SizedBox(width: AppSpaceTokens.s12),
              SizedBox.square(
                dimension: 44,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(context.appRadii.md),
                  child: const Skeleton(kind: SkeletonKind.media),
                ),
              ),
            ],
          ),
        );
      case SkeletonRowKind.bubbleReceived:
      case SkeletonRowKind.bubbleSent:
        final sent = kind == SkeletonRowKind.bubbleSent;
        return Padding(
          padding: pad,
          child: Align(
            alignment: sent
                ? AlignmentDirectional.centerEnd
                : AlignmentDirectional.centerStart,
            child: SizedBox(
              width: sent ? 200 : 240,
              height: 44,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(context.appRadii.xl),
                child: const Skeleton(kind: SkeletonKind.media),
              ),
            ),
          ),
        );
      case SkeletonRowKind.orderCard:
        // The Figma Order Card row (112 px): a 64 px thumbnail and three
        // lines.
        return Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpaceTokens.s16,
            vertical: AppSpaceTokens.s24,
          ),
          child: Row(
            children: <Widget>[
              SizedBox.square(
                dimension: 64,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(context.appRadii.md),
                  child: const Skeleton(kind: SkeletonKind.media),
                ),
              ),
              const SizedBox(width: AppSpaceTokens.s12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: AppSpaceTokens.s8,
                  children: <Widget>[
                    Skeleton.block(width: 180, height: 12),
                    Skeleton.block(width: 120, height: 12),
                    Skeleton.block(width: 80, height: 12),
                  ],
                ),
              ),
            ],
          ),
        );
      case SkeletonRowKind.feedPost:
        // The Figma `Skeleton Row` Feed Post (625:24386): header, 4:5 media,
        // three action discs, two caption lines.
        return const Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            SizedBox(
              height: 48,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: AppSpaceTokens.s16,
                  vertical: AppSpaceTokens.s6,
                ),
                child: Row(
                  children: <Widget>[
                    Skeleton.block(width: 36, height: 36, round: true),
                    SizedBox(width: AppSpaceTokens.s12),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Skeleton.block(width: 120, height: 12),
                        SizedBox(height: AppSpaceTokens.s6),
                        Skeleton.block(width: 80, height: 10),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            Skeleton(kind: SkeletonKind.photo),
            SizedBox(
              height: 44,
              child: Padding(
                padding: EdgeInsets.symmetric(
                  horizontal: AppSpaceTokens.s16,
                  vertical: AppSpaceTokens.s10,
                ),
                child: Row(
                  spacing: AppSpaceTokens.s16,
                  children: <Widget>[
                    Skeleton.block(width: 24, height: 24, round: true),
                    Skeleton.block(width: 24, height: 24, round: true),
                    Skeleton.block(width: 24, height: 24, round: true),
                  ],
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                AppSpaceTokens.s16,
                0,
                AppSpaceTokens.s16,
                AppSpaceTokens.s16,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpaceTokens.s8,
                children: <Widget>[
                  Skeleton.block(width: 200, height: 12),
                  Skeleton.block(width: 140, height: 12),
                ],
              ),
            ),
          ],
        );
      case SkeletonRowKind.reason:
        return Padding(
          padding: pad,
          child: Row(
            children: <Widget>[
              const SizedBox.square(
                dimension: 22,
                child: ClipOval(child: Skeleton(kind: SkeletonKind.media)),
              ),
              const SizedBox(width: AppSpaceTokens.s12),
              Expanded(child: _lines(first: 180, second: 120)),
            ],
          ),
        );
      case SkeletonRowKind.campaign:
        return Padding(
          padding: pad,
          child: SizedBox(
            height: 56,
            child: Row(
              children: <Widget>[
                SizedBox(
                  width: 48,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(context.appRadii.sm),
                    child: const Skeleton(kind: SkeletonKind.media),
                  ),
                ),
                const SizedBox(width: AppSpaceTokens.s12),
                Expanded(child: _lines(first: 150, second: 90)),
              ],
            ),
          ),
        );
      case SkeletonRowKind.person:
        // `PersonRow`: 68 px high, 20 px sides, the avatar, a 16 px gap, the
        // name line over a 2 px gap and the caption line.
        final type = context.appType;
        return ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 68),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: AppLayoutTokens.pageMargin,
            ),
            child: Row(
              children: <Widget>[
                const Skeleton(kind: SkeletonKind.avatar),
                const SizedBox(width: AppSpaceTokens.s16),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      SkeletonTextBar(style: type.name, width: 130),
                      const SizedBox(height: AppSpaceTokens.s2),
                      SkeletonTextBar(style: type.caption, width: 90),
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
    }
  }
}

/// SkeletonMenuRows — [count] loading rows the shape of a `MenuItem`
/// (52 px: a 24 px glyph, 16 px gap, one label line), for a sheet whose
/// choices are still loading. Nothing here is announced.
class SkeletonMenuRows extends StatelessWidget {
  const SkeletonMenuRows({this.count = 4, super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          for (var i = 0; i < count; i++)
            const SizedBox(
              height: 52,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
                child: Row(
                  spacing: AppSpaceTokens.s16,
                  children: <Widget>[
                    Skeleton.block(width: 24, height: 24, radius: 6),
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Skeleton.block(width: 140, height: 12),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
