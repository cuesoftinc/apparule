import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/date_block.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// NotificationRow — the Figma `Notification Row` set (527:4787): a 72 px row
/// with a 44 px avatar (a [DateBlock] for an event), the name in Name over
/// the sentence and age in Caption (up to two lines), an optional trailing
/// part (a 44 px thumb of the look, a Follow chip or a Live badge) and the
/// 8 px unread dot 4 px from the left edge.
class NotificationRow extends StatelessWidget {
  const NotificationRow({
    required this.name,
    required this.detail,
    required this.onPressed,
    this.image,
    this.unread = false,
    this.thumb,
    this.date,
    this.trailing,
    this.selected = false,
    super.key,
  });

  final String name;

  /// The sentence and the age, such as `liked your look · 2h`.
  final String detail;
  final ImageProvider<Object>? image;
  final bool unread;

  /// The post, reel or look this is about.
  final ImageProvider<Object>? thumb;

  /// An event reminder leads with the date instead of the avatar.
  final ({String month, String day})? date;

  /// A Follow chip or Live badge; wins over [thumb].
  final Widget? trailing;
  final VoidCallback? onPressed;

  /// The row whose post is open in the detail pane (iPad panes).
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final end =
        trailing ??
        (thumb == null
            ? null
            : AppPhoto(
                image: thumb,
                width: 44,
                height: 44,
                radius: context.appRadii.xs,
              ));
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.circular(context.appRadii.xs),
      semanticLabel: unread
          ? context.l10n.uiANotificationRowUnread(name, detail)
          : '$name $detail',
      builder: (context, state) => DecoratedBox(
        decoration: BoxDecoration(
          color: selected ? colors.accentTint : null,
          borderRadius: BorderRadius.circular(context.appRadii.xs),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 80),
          child: Stack(
            alignment: AlignmentDirectional.centerStart,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppLayoutTokens.pageMargin,
                  vertical: AppSpaceTokens.s12,
                ),
                child: Row(
                  spacing: AppSpaceTokens.s16,
                  children: <Widget>[
                    if (date case final date?)
                      DateBlock(month: date.month, day: date.day)
                    else
                      Avatar(name: name, image: image),
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: AppSpaceTokens.s2,
                        children: <Widget>[
                          Text(
                            name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type.name.copyWith(
                              color: colors.textPrimary,
                            ),
                          ),
                          // Two lines fill the 80 px row; a narrow list
                          // pane wraps the sentence before it cuts it.
                          Text(
                            detail,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: type.caption.copyWith(
                              color: colors.textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    ?end,
                  ],
                ),
              ),
              if (unread)
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: AppSpaceTokens.s4,
                  ),
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: colors.accentDefault,
                      shape: BoxShape.circle,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The loading drawing of a [NotificationRow]: the 80 px row with its 44
/// avatar, the name line over two lines of sentence, and the 44 thumb, so
/// the list keeps its rhythm when the rows land.
class NotificationRowSkeleton extends StatelessWidget {
  const NotificationRowSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return ExcludeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 80),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppLayoutTokens.pageMargin,
            vertical: AppSpaceTokens.s12,
          ),
          child: Row(
            spacing: AppSpaceTokens.s16,
            children: <Widget>[
              const Skeleton(kind: SkeletonKind.avatar),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpaceTokens.s2,
                  children: <Widget>[
                    SkeletonTextLine(style: type.name, width: 140),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        SkeletonTextLine(style: type.caption),
                        SkeletonTextLine(style: type.caption, width: 160),
                      ],
                    ),
                  ],
                ),
              ),
              Skeleton.block(
                width: 44,
                height: 44,
                radius: context.appRadii.xs,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
