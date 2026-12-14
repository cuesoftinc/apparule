import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_children_view.dart';
import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/chip_row.dart';
import 'package:apparule/src/core/ui/event_card.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/live_tile.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_week_list_card.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:apparule/src/routing/share_link_routes.dart' show reelLocation;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Which streams the Runways chips show.
enum RunwaysFilter { all, live, upcoming, replays }

/// Runways (Figma 419:7653): the chips, Live Now, Upcoming and Replays as
/// tiles, then the Fashion Weeks. Loading, Empty and Error replace the page.
class RunwaysScreen extends ConsumerStatefulWidget {
  const RunwaysScreen({super.key});

  @override
  ConsumerState<RunwaysScreen> createState() => _RunwaysScreenState();
}

class _RunwaysScreenState extends ConsumerState<RunwaysScreen> {
  RunwaysFilter _filter = RunwaysFilter.all;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final data = ref.watch(runwaysProvider);
    final weeks = ref.watch(runwayWeeksProvider);
    // No live on this deployment: no Live Now or Upcoming (the provider
    // keeps the replays), and an empty page says so plainly.
    final liveOn = ref.capabilityOn(Capability.live);
    final filter =
        !liveOn &&
            (_filter == RunwaysFilter.live || _filter == RunwaysFilter.upcoming)
        ? RunwaysFilter.all
        : _filter;
    return LivePage(
      title: l10n.runwaysTitle,
      body: switch (data) {
        AsyncValue(:final value?) when weeks.isLoading && value.items.isEmpty =>
          const _RunwaysSkeleton(),
        AsyncValue(:final value?) =>
          value.items.isEmpty &&
                  !value.hasMore &&
                  (weeks.value ?? const <FashionWeek>[]).isEmpty
              ? LiveStateView.empty(
                  icon: AppIcons.radio,
                  title: liveOn
                      ? l10n.runwaysEmptyTitle
                      : Capability.live.unavailableTitle(context.l10n),
                  body: liveOn
                      ? l10n.runwaysEmptyBody
                      : Capability.live.unavailableBody(context.l10n),
                  actionLabel: l10n.runwaysEmptyAction,
                  onAction: () =>
                      unawaited(const FashionWeeksRoute().push<void>(context)),
                )
              : _Loaded(
                  page: value,
                  notifier: ref.read(runwaysProvider.notifier),
                  weeks: weeks.value ?? const <FashionWeek>[],
                  filter: filter,
                  filters: <RunwaysFilter>[
                    for (final f in RunwaysFilter.values)
                      if (liveOn ||
                          (f != RunwaysFilter.live &&
                              f != RunwaysFilter.upcoming))
                        f,
                  ],
                  onFilter: (f) => setState(() => _filter = f),
                ),
        AsyncError() => LiveLoadFailed(
          title: l10n.runwaysErrorTitle,
          onRetry: () => ref.invalidate(runwaysProvider),
        ),
        _ => const _RunwaysSkeleton(),
      },
    );
  }
}

class _Loaded extends StatelessWidget {
  const _Loaded({
    required this.page,
    required this.notifier,
    required this.weeks,
    required this.filter,
    required this.filters,
    required this.onFilter,
  });

  final PagedState<LiveStream> page;
  final PagedNotifier<LiveStream> notifier;

  /// The fashion weeks under the streams (the first two are drawn).
  final List<FashionWeek> weeks;
  final RunwaysFilter filter;

  /// The chips drawn, in [RunwaysFilter] order.
  final List<RunwaysFilter> filters;
  final ValueChanged<RunwaysFilter> onFilter;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final labels = <String>[
      for (final f in filters)
        switch (f) {
          RunwaysFilter.all => l10n.runwaysFilterAll,
          RunwaysFilter.live => l10n.runwaysFilterLive,
          RunwaysFilter.upcoming => l10n.runwaysFilterUpcoming,
          RunwaysFilter.replays => l10n.runwaysFilterReplays,
        },
    ];
    final live = page.items.of(LiveState.live);
    final upcoming = page.items.of(LiveState.upcoming);
    final replays = page.items.of(LiveState.replay);
    bool show(RunwaysFilter f) => filter == RunwaysFilter.all || filter == f;

    Widget section(
      String title,
      List<LiveStream> streams, {
      required RunwaysFilter target,
      int? across,
    }) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AppSectionHead(
          title,
          actionLabel: filter == RunwaysFilter.all ? l10n.liveSeeAll : null,
          onAction: filter == RunwaysFilter.all ? () => onFilter(target) : null,
        ),
        RunwayTiles(streams: streams, across: across),
      ],
    );

    if (LiveLayout.wide(context)) {
      final sections = <(String, List<LiveStream>, RunwaysFilter)>[
        if (show(RunwaysFilter.live) && live.isNotEmpty)
          (l10n.runwaysSectionLive, live, RunwaysFilter.live),
        if (show(RunwaysFilter.upcoming) && upcoming.isNotEmpty)
          (l10n.runwaysSectionUpcoming, upcoming, RunwaysFilter.upcoming),
        if (show(RunwaysFilter.replays) && replays.isNotEmpty)
          (l10n.runwaysSectionReplays, replays, RunwaysFilter.replays),
      ];
      return PagedChildrenView<LiveStream>(
        state: page,
        notifier: notifier,
        skeleton: const RunwayTilesSkeleton(),
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.only(top: AppSpaceTokens.s4),
            child: ChipRow.filter(
              labels: labels,
              selected: <int>{filter.index},
              onToggle: (i) => onFilter(RunwaysFilter.values[i]),
            ),
          ),
          // Sections with fewer streams than a row holds stand side by
          // side, and every row of sections fills the width.
          RunwaySectionRows(
            spans: <int>[for (final s in sections) s.$2.length],
            section: (index, span) => section(
              sections[index].$1,
              sections[index].$2,
              target: sections[index].$3,
              across: span,
            ),
          ),
          if (filter == RunwaysFilter.all && weeks.isNotEmpty) ...<Widget>[
            AppSectionHead(
              l10n.runwaysSectionWeeks,
              actionLabel: l10n.liveSeeAll,
              onAction: () =>
                  unawaited(const FashionWeeksRoute().push<void>(context)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpaceTokens.s16,
                0,
                AppSpaceTokens.s16,
                AppSpaceTokens.s16,
              ),
              child: RunwayWeekGrid(
                children: <Widget>[
                  for (final week in weeks.take(2))
                    FashionWeekListCard(week: week),
                ],
              ),
            ),
          ],
        ],
      );
    }

    return PagedChildrenView<LiveStream>(
      state: page,
      notifier: notifier,
      skeleton: const RunwayTilesSkeleton(),
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.only(top: AppSpaceTokens.s4),
          child: ChipRow.filter(
            labels: labels,
            selected: <int>{filters.indexOf(filter)},
            onToggle: (i) => onFilter(filters[i]),
          ),
        ),
        if (show(RunwaysFilter.live) && live.isNotEmpty)
          section(l10n.runwaysSectionLive, live, target: RunwaysFilter.live),
        if (show(RunwaysFilter.upcoming) && upcoming.isNotEmpty)
          section(
            l10n.runwaysSectionUpcoming,
            upcoming,
            target: RunwaysFilter.upcoming,
          ),
        if (show(RunwaysFilter.replays) && replays.isNotEmpty)
          section(
            l10n.runwaysSectionReplays,
            replays,
            target: RunwaysFilter.replays,
          ),
        if (filter == RunwaysFilter.all && weeks.isNotEmpty) ...<Widget>[
          AppSectionHead(
            l10n.runwaysSectionWeeks,
            actionLabel: l10n.liveSeeAll,
            onAction: () =>
                unawaited(const FashionWeeksRoute().push<void>(context)),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpaceTokens.s16,
              0,
              AppSpaceTokens.s16,
              AppSpaceTokens.s16,
            ),
            child: RunwayWeekGrid(
              children: <Widget>[
                for (final week in weeks.take(2))
                  FashionWeekListCard(week: week),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// The fashion week cards under the Runways sections: as many columns of
/// 3:4 cards as the width holds at [LiveLayout.minWeek], one on a phone. The
/// loaded page and its loading layout share it, so they match.
class RunwayWeekGrid extends StatelessWidget {
  const RunwayWeekGrid({required this.children, super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => LiveGrid(
      columns: LiveLayout.columns(
        box.maxWidth,
        min: LiveLayout.minWeek,
        most: 3,
      ),
      runGap: AppSpaceTokens.s24,
      children: children,
    ),
  );
}

/// How a row of Live Tiles fills [width]: two or more across, the row
/// filled edge to edge; on the iPad each tile keeps at least
/// [LiveLayout.minTile]. Every tile is the one 3:4 portrait ([LiveTile]).
({int across, double width, double height, double gap}) runwayTileGrid(
  BuildContext context,
  double width, {
  int? across,
}) {
  if (!LiveLayout.wide(context)) {
    const gap = AppSpaceTokens.s8;
    final across = (width / (LiveTile.phoneWidth + gap)).floor().clamp(2, 8);
    final tile = (width - gap * (across - 1)) / across;
    return (
      across: across,
      width: tile,
      height: LiveTile.heightFor(tile),
      gap: gap,
    );
  }
  const gap = LiveLayout.tileGap;
  final count =
      across ??
      LiveLayout.columns(width, min: LiveLayout.minTile, gap: gap, least: 2);
  final tile = LiveLayout.cell(width, count, gap: gap);
  return (
    across: count,
    width: tile,
    height: LiveTile.heightFor(tile),
    gap: gap,
  );
}

/// Packs sections of [counts] streams into rows of [across] tiles: a
/// section takes as many tiles of a row as it has streams (a full row at
/// most), and the next section stands beside it while the row has room.
/// Each row lists (section index, tiles taken).
List<List<(int, int)>> packRunwaySections(List<int> counts, int across) {
  final rows = <List<(int, int)>>[];
  var row = <(int, int)>[];
  var used = 0;
  for (var i = 0; i < counts.length; i++) {
    final span = counts[i].clamp(1, across);
    if (used + span > across && row.isNotEmpty) {
      rows.add(row);
      row = <(int, int)>[];
      used = 0;
    }
    row.add((i, span));
    used += span;
  }
  if (row.isNotEmpty) rows.add(row);
  return rows;
}

/// The iPad Runways sections in rows: sections of [spans] tiles packed
/// side by side ([packRunwaySections]), each row stretched across the page
/// so no row leaves a hole where a tile would stand. The loaded page and
/// its loading layout share it, so they match.
class RunwaySectionRows extends StatelessWidget {
  const RunwaySectionRows({
    required this.spans,
    required this.section,
    super.key,
  });

  final List<int> spans;

  /// The narrowest a section stands at the normal text size: its heading
  /// beside See All.
  static const double minSectionWidth = 170;

  /// Section `index` drawn `span` tiles across.
  final Widget Function(int index, int span) section;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final grid = runwayTileGrid(
        context,
        box.maxWidth - 2 * LiveLayout.partInset,
      );
      // A section is never narrower than its heading and See All need, so
      // larger text stands fewer sections side by side.
      final least =
          (MediaQuery.textScalerOf(context).scale(minSectionWidth) /
                  (grid.width + grid.gap))
              .ceil();
      final widths = <int>[
        for (final span in spans) math.max(span, least).clamp(1, grid.across),
      ];
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (final row in packRunwaySections(widths, grid.across))
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (final (index, span) in row)
                  Expanded(
                    flex: span,
                    child: section(index, math.min(span, spans[index])),
                  ),
              ],
            ),
        ],
      );
    },
  );
}

/// Streams as Live Tiles two or more across, the row filled edge to edge.
class RunwayTiles extends StatelessWidget {
  const RunwayTiles({required this.streams, this.across, super.key});

  final List<LiveStream> streams;

  /// The tiles a row holds on the iPad, when a section stands beside
  /// others; null fits as many as the width takes.
  final int? across;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
    child: LayoutBuilder(
      builder: (context, box) {
        final grid = runwayTileGrid(context, box.maxWidth, across: across);
        return Wrap(
          spacing: grid.gap,
          runSpacing: grid.gap,
          children: <Widget>[
            for (final s in streams)
              RunwayStreamTile(stream: s, width: grid.width),
          ],
        );
      },
    ),
  );
}

/// One stream as a Live Tile; a replay opens its post, a stream the viewer.
class RunwayStreamTile extends StatelessWidget {
  const RunwayStreamTile({
    required this.stream,
    this.width = LiveTile.phoneWidth,
    super.key,
  });

  final LiveStream stream;
  final double width;

  @override
  Widget build(BuildContext context) {
    final kind = switch (stream.state) {
      LiveState.live => LiveTileKind.live,
      LiveState.upcoming => LiveTileKind.upcoming,
      _ => LiveTileKind.replay,
    };
    return LiveTile(
      width: width,
      focus: LiveLayout.wide(context),
      kind: kind,
      title: stream.title,
      host: stream.hostName,
      hostImage: livePicture(stream.hostAvatarAsset, width: ImageWidth.avatar),
      image: livePicture(stream.posterAsset, width: ImageWidth.card),
      meta: stream.state == LiveState.upcoming && stream.startsAt != null
          ? formatEventStamp(stream.startsAt!)
          : formatCount(stream.watching),
      // A replay is a Reel of kind `replay`: it plays in the Reels player.
      onPressed: () => unawaited(
        stream.state == LiveState.replay
            ? context.push<void>(reelLocation(stream.id))
            : LiveViewerRoute(id: stream.id).push<void>(context),
      ),
    );
  }
}

/// Live Tile skeletons laid out as [RunwayTiles] lays its tiles: [across]
/// to a row (as many as the width takes when null), one row, the sides and
/// the tile grid the loaded row uses.
class RunwayTilesSkeleton extends StatelessWidget {
  const RunwayTilesSkeleton({this.across, super.key});

  final int? across;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
    child: LayoutBuilder(
      builder: (context, box) {
        final grid = runwayTileGrid(context, box.maxWidth, across: across);
        return Wrap(
          spacing: grid.gap,
          runSpacing: grid.gap,
          children: <Widget>[
            for (var i = 0; i < grid.across; i++)
              LiveTileSkeleton(width: grid.width),
          ],
        );
      },
    ),
  );
}

/// The Runways loading layout: the chips, a section of Live Tiles and the
/// fashion week cards, drawn with the loaded page's own layout widgets
/// ([RunwayTiles]' grid, [RunwaySectionRows], [RunwayWeekGrid]) so the
/// tiles, columns and cards arrive where their skeletons stood.
class _RunwaysSkeleton extends StatelessWidget {
  const _RunwaysSkeleton();

  @override
  Widget build(BuildContext context) => ListView(
    physics: const NeverScrollableScrollPhysics(),
    padding: const EdgeInsets.only(top: AppSpaceTokens.s4),
    children: <Widget>[
      // The chip row: All, Live Now, Upcoming and Replays.
      const LiveChipsSkeleton(widths: <double>[38, 78, 86, 72]),
      if (LiveLayout.wide(context))
        RunwaySectionRows(
          spans: const <int>[1, 1, 1],
          section: (index, span) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const AppSectionHeadSkeleton(action: true),
              RunwayTilesSkeleton(across: span),
            ],
          ),
        )
      else ...const <Widget>[
        AppSectionHeadSkeleton(action: true),
        RunwayTilesSkeleton(),
      ],
      const AppSectionHeadSkeleton(action: true),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
        child: RunwayWeekGrid(
          children: <Widget>[
            for (var i = 0; i < 2; i++) const FashionWeekCardSkeleton(),
          ],
        ),
      ),
    ],
  );
}
