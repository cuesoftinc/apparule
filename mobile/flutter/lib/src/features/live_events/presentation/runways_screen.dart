import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/chip_row.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/live_tile.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/utils/formats.dart';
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
    return LivePage(
      title: l10n.runwaysTitle,
      body: switch (data) {
        AsyncValue(:final value?) =>
          value.isEmpty && value.weeks.isEmpty
              ? LiveStateView.empty(
                  icon: AppIcons.radio,
                  title: l10n.runwaysEmptyTitle,
                  body: l10n.runwaysEmptyBody,
                  actionLabel: l10n.runwaysEmptyAction,
                  onAction: () => unawaited(
                    const FashionWeeksRoute().push<void>(context),
                  ),
                )
              : _Loaded(
                  data: value,
                  filter: _filter,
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
    required this.onFilter,
  });

  final RunwaysData data;
  final RunwaysFilter filter;
  final ValueChanged<RunwaysFilter> onFilter;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final labels = <String>[
      l10n.runwaysFilterAll,
      l10n.runwaysFilterLive,
      l10n.runwaysFilterUpcoming,
      l10n.runwaysFilterReplays,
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
          // side, so the page fills the width however few are on.
          LayoutBuilder(
            builder: (context, box) {
              final across = runwayTileGrid(
                context,
                box.maxWidth - 2 * LiveLayout.partInset,
              ).across;
              final rows = packRunwaySections(
                <int>[for (final s in sections) s.$2.length],
                across,
              );
              // One row of sections stretches across the page; a short
              // last row of several keeps the tile size of the rows above.
              final stretch = rows.length == 1;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  for (final row in rows)
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        for (final (index, span) in row)
                          Expanded(
                            flex: span,
                            child: section(
                              sections[index].$1,
                              sections[index].$2,
                              target: sections[index].$3,
                              across: span,
                            ),
                          ),
                        if (!stretch &&
                            row.fold<int>(0, (sum, e) => sum + e.$2) < across)
                          Spacer(
                            flex:
                                across -
                                row.fold<int>(0, (sum, e) => sum + e.$2),
                          ),
                      ],
                    ),
                ],
              );
            },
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
              child: LiveGrid(
                columns: 2,
                children: <Widget>[
                  for (final week in data.weeks.take(2))
                    FashionWeekListCard(week: week),
                ],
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
            selected: <int>{filter.index},
            onToggle: (i) => onFilter(RunwaysFilter.values[i]),
          ),
        ),
        if (show(RunwaysFilter.live) && live.isNotEmpty)
          section(
            l10n.runwaysSectionLive,
            live,
            target: RunwaysFilter.live,
          ),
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

/// How a row of Live Tiles fills [width]: two or more across, the row
/// filled edge to edge; on the iPad each tile keeps at least
/// [LiveLayout.minTile] and stays near square.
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
  const gap = LiveLayout.tileGap;
  final count =
      across ??
      LiveLayout.columns(width, min: LiveLayout.minTile, gap: gap, least: 2);
  final tile = LiveLayout.cell(width, count, gap: gap);
  return (
    across: count,
    width: tile,
    height: LiveLayout.tileHeight(context, tile),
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

/// The iPad loading layout: the chips, a row of tiles as wide as the
/// loaded grid and the two fashion week cards side by side.
class _WideRunwaysSkeleton extends StatelessWidget {
  const _WideRunwaysSkeleton();

  @override
  Widget build(BuildContext context) => ListView(
    physics: const NeverScrollableScrollPhysics(),
    padding: const EdgeInsets.all(AppSpaceTokens.s16),
    children: <Widget>[
      const Row(
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          LiveBar(width: 44, height: 40, radius: 20),
          LiveBar(width: 92, height: 40, radius: 20),
          LiveBar(width: 92, height: 40, radius: 20),
          LiveBar(width: 92, height: 40, radius: 20),
        ],
      ),
      const SizedBox(height: AppSpaceTokens.s16),
      const LiveBar(width: 96, height: 16),
      const SizedBox(height: AppSpaceTokens.s12),
      LayoutBuilder(
        builder: (context, box) {
          final grid = runwayTileGrid(context, box.maxWidth);
          return Row(
            spacing: grid.gap,
            children: <Widget>[
              for (var i = 0; i < grid.across; i++)
                LiveBar(width: grid.width, height: grid.height, radius: 16),
            ],
          );
        },
      ),
      const SizedBox(height: AppSpaceTokens.s24),
      const LiveBar(width: 120, height: 16),
      const SizedBox(height: AppSpaceTokens.s12),
      LayoutBuilder(
        builder: (context, box) {
          final w = LiveLayout.cell(box.maxWidth, 2);
          return Row(
            spacing: LiveLayout.gridGap,
            children: <Widget>[
              for (var i = 0; i < 2; i++)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpaceTokens.s8,
                  children: <Widget>[
                    LiveBar(width: w, height: w * 140 / 353, radius: 16),
                    const LiveBar(width: 220, height: 20),
                    const LiveBar(width: 160, height: 14),
                  ],
                ),
            ],
          );
        },
      ),
    ],
  );
}
