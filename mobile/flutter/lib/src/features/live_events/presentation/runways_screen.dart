import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/stream_column.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/chip_row.dart';
import 'package:apparule/src/core/ui/event_card.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/live_tile.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_week_list_card.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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
        AsyncValue(:final value?) =>
          value.isEmpty && value.weeks.isEmpty
              ? LiveStateView.empty(
                  icon: AppIcons.radio,
                  title: liveOn
                      ? l10n.runwaysEmptyTitle
                      : Capability.live.unavailableTitle,
                  body: liveOn
                      ? l10n.runwaysEmptyBody
                      : Capability.live.unavailableBody,
                  actionLabel: l10n.runwaysEmptyAction,
                  onAction: () =>
                      unawaited(const FashionWeeksRoute().push<void>(context)),
                )
              : _Loaded(
                  data: value,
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
    required this.data,
    required this.filter,
    required this.filters,
    required this.onFilter,
  });

  final RunwaysData data;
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
    final live = data.of(LiveState.live);
    final upcoming = data.of(LiveState.upcoming);
    final replays = data.of(LiveState.replay);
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
      return ListView(
        padding: appScrollPadding(
          context,
          const EdgeInsets.only(bottom: AppSpaceTokens.s24),
        ),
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
          if (filter == RunwaysFilter.all && data.weeks.isNotEmpty) ...<Widget>[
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
              // The weeks are a stream: one column (C121).
              child: StreamColumn(
                child: LiveGrid(
                  columns: 1,
                  runGap: AppSpaceTokens.s24,
                  children: <Widget>[
                    for (final week in data.weeks.take(2))
                      FashionWeekListCard(week: week),
                  ],
                ),
              ),
            ),
          ],
        ],
      );
    }

    return ListView(
      padding: appScrollPadding(
        context,
        const EdgeInsets.only(bottom: AppSpaceTokens.s24),
      ),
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
        if (filter == RunwaysFilter.all && data.weeks.isNotEmpty) ...<Widget>[
          AppSectionHead(
            l10n.runwaysSectionWeeks,
            actionLabel: l10n.liveSeeAll,
            onAction: () =>
                unawaited(const FashionWeeksRoute().push<void>(context)),
          ),
          for (final week in data.weeks.take(2))
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpaceTokens.s16,
                0,
                AppSpaceTokens.s16,
                AppSpaceTokens.s16,
              ),
              child: FashionWeekListCard(week: week),
            ),
        ],
      ],
    );
  }
}

/// The columns of the two fashion weeks under the iPad Runways sections:
/// side by side in landscape; one under another at the page's width in
/// portrait, where the sections take one row and the weeks' wide covers
/// carry the rest of the page.
int runwayWeekColumns(BuildContext context) =>
    AdaptiveMetrics.isLandscape(context.windowSize) ? 2 : 1;

/// How a row of Live Tiles fills [width]: as many of the one tile across as
/// the width holds, never fewer than two.
({int across, double width, double height, double gap}) runwayTileGrid(
  BuildContext context,
  double width, {
  int? across,
}) {
  if (!LiveLayout.wide(context)) {
    const gap = AppSpaceTokens.s8;
    final across = (width / (170 + gap)).floor().clamp(2, 8);
    return (
      across: across,
      width: (width - gap * (across - 1)) / across,
      height: LiveLayout.phoneTileHeight,
      gap: gap,
    );
  }
  // One Live Tile everywhere (the phone's 170 x 260, 12 apart on the iPad):
  // only the number across follows the width (C86).
  const gap = LiveLayout.tileGap;
  const tile = LiveLayout.phoneTileWidth;
  final count =
      across ?? LiveLayout.columns(width, min: tile, gap: gap, least: 2);
  return (
    across: count,
    width: tile,
    height: LiveLayout.phoneTileHeight,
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
              RunwayStreamTile(
                stream: s,
                width: grid.width,
                height: grid.height,
              ),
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
    this.width = 170,
    this.height = LiveLayout.phoneTileHeight,
    super.key,
  });

  final LiveStream stream;
  final double width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final kind = switch (stream.state) {
      LiveState.live => LiveTileKind.live,
      LiveState.upcoming => LiveTileKind.upcoming,
      _ => LiveTileKind.replay,
    };
    return LiveTile(
      width: width,
      height: height,
      focus: LiveLayout.wide(context),
      kind: kind,
      title: stream.title,
      host: stream.hostName,
      hostImage: livePicture(stream.hostAvatarAsset),
      image: livePicture(stream.posterAsset),
      meta: stream.state == LiveState.upcoming && stream.startsAt != null
          ? formatEventStamp(stream.startsAt!)
          : formatCount(stream.watching),
      onPressed: () => unawaited(
        (stream.state == LiveState.replay
                ? PostDetailRoute(id: stream.id)
                : LiveViewerRoute(id: stream.id))
            .push<void>(context),
      ),
    );
  }
}

class _RunwaysSkeleton extends StatelessWidget {
  const _RunwaysSkeleton();

  @override
  Widget build(BuildContext context) =>
      LiveLayout.wide(context) ? const _WideRunwaysSkeleton() : _phone(context);

  Widget _phone(BuildContext context) => ListView(
    physics: const NeverScrollableScrollPhysics(),
    padding: const EdgeInsets.all(AppSpaceTokens.s16),
    children: <Widget>[
      const Row(
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          LiveBar(width: 44, height: 40, radius: 20),
          LiveBar(width: 92, height: 40, radius: 20),
          LiveBar(width: 92, height: 40, radius: 20),
        ],
      ),
      const SizedBox(height: AppSpaceTokens.s16),
      const LiveBar(width: 96, height: 16),
      const SizedBox(height: AppSpaceTokens.s12),
      LayoutBuilder(
        builder: (context, box) {
          final w = (box.maxWidth - AppSpaceTokens.s8) / 2;
          return Row(
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              LiveBar(width: w, height: 260, radius: 16),
              LiveBar(width: w, height: 260, radius: 16),
            ],
          );
        },
      ),
      const SizedBox(height: AppSpaceTokens.s24),
      const LiveBar(width: 120, height: 16),
      const SizedBox(height: AppSpaceTokens.s12),
      LayoutBuilder(
        builder: (context, box) =>
            LiveBar(width: box.maxWidth, height: 140, radius: 16),
      ),
    ],
  );
}

/// The iPad loading layout, drawn as the loaded page is: the four chips,
/// the Live Now, Upcoming and Replays sections side by side (one tile
/// each, as [RunwaySectionRows] lays them) and the two fashion week cards.
class _WideRunwaysSkeleton extends StatelessWidget {
  const _WideRunwaysSkeleton();

  /// A loading tile, for layout tests.
  @visibleForTesting
  static const Key tileKey = ValueKey<String>('runways-skeleton-tile');

  @override
  Widget build(BuildContext context) => ListView(
    physics: const NeverScrollableScrollPhysics(),
    padding: const EdgeInsets.only(top: AppSpaceTokens.s4),
    children: <Widget>[
      // The chip row: All, Live Now, Upcoming and Replays.
      const SizedBox(
        height: 44,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
          child: Row(
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              LiveBar(width: 38, height: 32, radius: 16),
              LiveBar(width: 78, height: 32, radius: 16),
              LiveBar(width: 86, height: 32, radius: 16),
              LiveBar(width: 72, height: 32, radius: 16),
            ],
          ),
        ),
      ),
      RunwaySectionRows(
        spans: const <int>[1, 1, 1],
        section: (index, span) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
          child: LayoutBuilder(
            builder: (context, box) {
              final grid = runwayTileGrid(context, box.maxWidth, across: span);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const SizedBox(
                    height: 48,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: LiveBar(width: 96, height: 16),
                    ),
                  ),
                  LiveBar(
                    key: tileKey,
                    width: grid.width,
                    height: grid.height,
                    radius: 16,
                  ),
                ],
              );
            },
          ),
        ),
      ),
      const SizedBox(
        height: 48,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
          child: Align(
            alignment: Alignment.centerLeft,
            child: LiveBar(width: 120, height: 16),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
        child: LayoutBuilder(
          builder: (context, box) {
            final w = math.min(box.maxWidth, StreamLayout.maxWidth);
            return StreamColumn(
              child: LiveGrid(
                columns: 1,
                runGap: AppSpaceTokens.s24,
                children: <Widget>[
                  for (var i = 0; i < 2; i++)
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: AppSpaceTokens.s8,
                      children: <Widget>[
                        LiveBar(
                          width: w,
                          height: w / FashionWeekCard.wideCoverAspect,
                          radius: 16,
                        ),
                        const LiveBar(width: 220, height: 20),
                        const LiveBar(width: 160, height: 14),
                      ],
                    ),
                ],
              ),
            );
          },
        ),
      ),
    ],
  );
}
