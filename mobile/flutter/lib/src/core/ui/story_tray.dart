import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// One tray entry: plain values, no domain type.
@immutable
class StoryTrayItem {
  const StoryTrayItem({
    required this.id,
    required this.name,
    required this.image,
    required this.kind,
    this.label,
    this.addBadge = true,
  });

  final String id;
  final String name;
  final ImageProvider<Object>? image;
  final StoryRingKind kind;

  /// The caption under the ring; [name] when null.
  final String? label;

  /// Own Add: the plus, drawn only where a story can be made.
  final bool addBadge;
}

/// The Figma `Story Tray` State axis (276:975).
enum StoryTrayState { defaultState, loading, empty }

/// StoryTray — the Figma `Story Tray` set (276:975): the row of rings on
/// top of the feed. Live first, then Your Story, then followed designers;
/// the caller orders [items]. Loading mirrors the loaded layout; Empty
/// keeps only the own ring.
class StoryTray extends StatelessWidget {
  const StoryTray({
    required this.items,
    required this.onOpen,
    this.state = StoryTrayState.defaultState,
    this.emptyHint,
    super.key,
  });

  final List<StoryTrayItem> items;
  final ValueChanged<StoryTrayItem> onOpen;
  final StoryTrayState state;

  /// Empty: the line beside the own ring.
  final String? emptyHint;

  bool get _showHint => state == StoryTrayState.empty && emptyHint != null;

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    final loading = state == StoryTrayState.loading;
    final shown = state == StoryTrayState.empty
        ? items.where((i) => i.kind == StoryRingKind.ownAdd).toList()
        : items;
    // The caption line grows with the text scale; the tray grows with it.
    final captionLine =
        (type.micro12.fontSize ?? 12) * (type.micro12.height ?? 1);
    final extra =
        MediaQuery.textScalerOf(context).scale(captionLine) - captionLine;
    final count = loading ? 5 : shown.length + (_showHint ? 1 : 0);
    return SizedBox(
      height:
          116 +
          (captionLine - AppSpaceTokens.s16) +
          (extra > 0 ? extra.ceilToDouble() : 0),
      child: LayoutBuilder(
        builder: (context, box) => _row(
          context,
          shown: shown,
          loading: loading,
          count: count,
          startPad: _startPad(context, box.maxWidth, count),
        ),
      ),
    );
  }

  /// The iPad frames centre a tray that fits its column; a phone's tray
  /// always starts at the page margin and scrolls.
  double _startPad(BuildContext context, double width, int count) {
    if (context.windowClass.isCompact || _showHint || count == 0) {
      return AppLayoutTokens.pageMargin;
    }
    final content = count * 72.0 + (count - 1) * AppSpaceTokens.s12;
    final pad = (width - content) / 2;
    return pad > AppLayoutTokens.pageMargin ? pad : AppLayoutTokens.pageMargin;
  }

  Widget _row(
    BuildContext context, {
    required List<StoryTrayItem> shown,
    required bool loading,
    required int count,
    required double startPad,
  }) {
    final colors = context.appColors;
    final type = context.appType;
    return ListView.separated(
      scrollDirection: Axis.horizontal,
      padding: EdgeInsets.fromLTRB(
        startPad,
        AppSpaceTokens.s8,
        AppLayoutTokens.pageMargin,
        AppSpaceTokens.s12,
      ),
      itemCount: count,
      separatorBuilder: (_, _) => const SizedBox(width: AppSpaceTokens.s12),
      itemBuilder: (context, index) {
        if (loading) return const _TrayItemSkeleton();
        if (index == shown.length) {
          return Padding(
            padding: const EdgeInsets.only(top: AppSpaceTokens.s12),
            child: Text(
              emptyHint!,
              style: type.caption.copyWith(color: colors.textSecondary),
            ),
          );
        }
        final item = shown[index];
        final seen = item.kind == StoryRingKind.seen;
        return SizedBox(
          width: 72,
          child: Column(
            children: <Widget>[
              StoryRing(
                name: item.name,
                image: item.image,
                kind: item.kind,
                addBadge: item.addBadge,
                onPressed: () => onOpen(item),
              ),
              const SizedBox(height: AppSpaceTokens.s8),
              Text(
                item.label ?? item.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                strutStyle: StrutStyle.fromTextStyle(
                  type.micro12,
                  forceStrutHeight: true,
                ),
                style: type.micro12.copyWith(
                  color: seen ? colors.textSecondary : colors.textPrimary,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _TrayItemSkeleton extends StatelessWidget {
  const _TrayItemSkeleton();

  @override
  Widget build(BuildContext context) {
    return const SizedBox(
      width: 72,
      child: Column(
        children: <Widget>[
          SizedBox.square(
            dimension: 72,
            child: ClipOval(child: Skeleton(kind: SkeletonKind.media)),
          ),
          SizedBox(height: AppSpaceTokens.s8),
          SizedBox(width: 48, child: Skeleton()),
        ],
      ),
    );
  }
}
