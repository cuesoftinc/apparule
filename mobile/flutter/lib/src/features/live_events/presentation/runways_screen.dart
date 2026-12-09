import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/chip_row.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/live_tile.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_week_list_card.dart';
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
    }) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        AppSectionHead(
          title,
          actionLabel: filter == RunwaysFilter.all ? l10n.liveSeeAll : null,
          onAction: filter == RunwaysFilter.all ? () => onFilter(target) : null,
        ),
        RunwayTiles(streams: streams),
      ],
    );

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

/// Streams as Live Tiles two or more across, the row filled edge to edge.
class RunwayTiles extends StatelessWidget {
  const RunwayTiles({required this.streams, super.key});

  final List<LiveStream> streams;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
    child: LayoutBuilder(
      builder: (context, box) {
        const gap = AppSpaceTokens.s8;
        final across = (box.maxWidth / (170 + gap)).floor().clamp(2, 8);
        final width = (box.maxWidth - gap * (across - 1)) / across;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: <Widget>[
            for (final s in streams) RunwayStreamTile(stream: s, width: width),
          ],
        );
      },
    ),
  );
}

/// One stream as a Live Tile; a replay opens its post, a stream the viewer.
class RunwayStreamTile extends StatelessWidget {
  const RunwayStreamTile({required this.stream, this.width = 170, super.key});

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
