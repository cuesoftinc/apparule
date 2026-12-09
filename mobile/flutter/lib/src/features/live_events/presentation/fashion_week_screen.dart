import 'dart:async' show unawaited;

import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/stream_column.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/chip_row.dart';
import 'package:apparule/src/core/ui/event_card.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/live_format.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart';
import 'package:apparule/src/features/live_events/presentation/live_panes.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/live_events/presentation/runways_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Fashion Week (Figma 419:11550): the week's cover, name, dates and counts,
/// then Runways and Events chips over the week's streams and event rows.
class FashionWeekScreen extends ConsumerStatefulWidget {
  const FashionWeekScreen({required this.id, super.key});

  final String id;

  @override
  ConsumerState<FashionWeekScreen> createState() => _FashionWeekScreenState();
}

class _FashionWeekScreenState extends ConsumerState<FashionWeekScreen> {
  /// The person's pick of the chips; null shows Runways when the week has
  /// any, else its Events.
  bool? _events;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final detail = ref.watch(fashionWeekDetailProvider(widget.id));
    return LivePage(
      title: l10n.fashionWeekTitle,
      body: switch (detail) {
        AsyncValue(:final value?) => _body(context, value),
        AsyncError(:final error) when isNotFound(error) =>
          LiveStateView.noAccess(
            title: l10n.fashionWeekErrorTitle,
            actionLabel: l10n.fashionWeekEmptyAction,
            onAction: () =>
                unawaited(const FashionWeeksRoute().push<void>(context)),
          ),
        AsyncError() => LiveLoadFailed(
          title: l10n.fashionWeekErrorTitle,
          onRetry: () => ref.invalidate(fashionWeekDetailProvider(widget.id)),
        ),
        _ => const _WeekSkeleton(),
      },
    );
  }

  Widget _body(BuildContext context, FashionWeekDetail detail) {
    final l10n = context.l10n;
    final week = detail.week;
    final empty = detail.events.isEmpty && detail.runways.isEmpty;
    final header = FashionWeekCardHeader(
      week: week,
      cover: detail.cover,
      counts: l10n.fashionWeeksCounts(
        detail.runways.length,
        detail.events.length,
      ),
    );
    if (empty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          header,
          Expanded(
            child: LiveStateView.empty(
              icon: AppIcons.calendar,
              title: l10n.fashionWeekEmptyTitle,
              body: l10n.fashionWeekEmptyBody,
              actionLabel: l10n.fashionWeekEmptyAction,
              onAction: () =>
                  unawaited(const FashionWeeksRoute().push<void>(context)),
            ),
          ),
        ],
      );
    }
    // The chip that is on is the list that shows: a week with no runways
    // opens on its Events.
    final events = _events ?? detail.runways.isEmpty;
    final showRunways = !events;
    return ListView(
      padding: appScrollPadding(
        context,
        const EdgeInsets.only(bottom: AppSpaceTokens.s24),
      ),
      children: <Widget>[
        header,
        const SizedBox(height: AppSpaceTokens.s16),
        ChipRow.filter(
          labels: <String>[
            l10n.fashionWeekTabRunways,
            l10n.fashionWeekTabEvents,
          ],
          selected: <int>{if (events) 1 else 0},
          onToggle: (i) => setState(() => _events = i == 1),
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        if (showRunways && detail.runways.isNotEmpty)
          RunwayTiles(streams: detail.runways),
        if (showRunways && detail.runways.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s32),
            child: StateMessage(
              kind: StateMessageKind.empty,
              icon: AppIcons.calendar,
              title: l10n.runwaysEmptyTitle,
              body: l10n.fashionWeekEmptyBody,
            ),
          ),
        if (!showRunways && detail.events.isNotEmpty)
          ...eventRows(context, detail.events),
        if (showRunways &&
            detail.runways.isNotEmpty &&
            detail.events.isNotEmpty) ...<Widget>[
          AppSectionHead(
            l10n.fashionWeekEventsHead,
            actionLabel: l10n.liveSeeAll,
            onAction: () => setState(() => _events = true),
          ),
          ...eventRows(context, detail.events.take(2).toList()),
        ],
      ],
    );
  }
}

/// The week's head on its own page: the card without a tap.
class FashionWeekCardHeader extends StatelessWidget {
  const FashionWeekCardHeader({
    required this.week,
    required this.cover,
    required this.counts,
    super.key,
  });

  final FashionWeek week;
  final String cover;
  final String counts;

  @override
  Widget build(BuildContext context) => Padding(
    // On an iPad the cover fills its pane edge to edge; the phone insets it.
    padding: EdgeInsets.symmetric(
      horizontal: LiveLayout.wide(context) ? 0 : AppSpaceTokens.s16,
    ),
    child: LayoutBuilder(
      builder: (context, box) => FashionWeekCard(
        name: week.name,
        range: liveDateRange(week.first, week.last),
        place: week.city,
        cover: livePicture(cover),
        eventsLabel: counts,
        actionLabel: context.l10n.fashionWeeksViewShows,
        onPressed: null,
        bleed: LiveLayout.wide(context),
        coverHeight: LiveLayout.wide(context)
            ? weekCoverHeight(box.maxWidth)
            : null,
      ),
    ),
  );
}

/// A week's cover across an iPad page or pane: a band 2.4 times as wide
/// as it is tall, 200 to 340, so the model's face and the garment both
/// show.
double weekCoverHeight(double width) =>
    (width / 2.4).clamp(200.0, 340.0).roundToDouble();

/// Event rows under a heading: one per line at every width (C121), the
/// stream column centred across an iPad page.
List<Widget> eventRows(BuildContext context, List<Event> events) {
  final rows = <Widget>[
    for (final e in events)
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
        child: EventRowCard(event: e),
      ),
  ];
  return <Widget>[
    if (LiveLayout.wide(context))
      StreamColumn(child: Column(children: rows))
    else
      ...rows,
  ];
}

/// One event as a row: the date block, title, place and going count, and the
/// cover as a thumbnail; it opens the event.
class EventRowCard extends StatelessWidget {
  const EventRowCard({required this.event, super.key});

  final Event event;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return EventCard(
      layout: EventCardLayout.row,
      title: event.title,
      month: liveMonth(event.startsAt),
      day: '${event.startsAt.day}',
      meta: eventRowMeta(event),
      goingLabel: l10n.eventsGoing('${event.going}'),
      cover: livePicture(event.coverAsset),
      onPressed: () => openLiveEvent(context, event.id),
      selected: LiveListPane.selectedOf(context) == event.id,
    );
  }
}

/// `Eko Hotel, Lagos · Sat 12 Dec`.
String eventRowMeta(Event event) {
  final place = event.place;
  final day = liveDay(event.startsAt);
  return place.isEmpty ? day : '$place · $day';
}

/// A week's page while it loads: the detail pane beside the Fashion Weeks
/// list while the list itself is still loading.
class FashionWeekLoadingPage extends StatelessWidget {
  const FashionWeekLoadingPage({super.key});

  @override
  Widget build(BuildContext context) => LivePage(
    title: context.l10n.fashionWeekTitle,
    body: const _WeekSkeleton(),
  );
}

class _WeekSkeleton extends StatelessWidget {
  const _WeekSkeleton();

  @override
  Widget build(BuildContext context) {
    // The loaded page's cover runs edge to edge on an iPad, the rest sits on
    // the page margin.
    final wide = LiveLayout.wide(context);
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: EdgeInsets.symmetric(
        horizontal: wide ? 0 : AppSpaceTokens.s16,
        vertical: AppSpaceTokens.s16,
      ),
      children: <Widget>[
        LayoutBuilder(
          builder: (context, box) => LiveBar(
            width: box.maxWidth,
            height: wide ? weekCoverHeight(box.maxWidth) : 140,
            radius: wide ? 0 : 16,
          ),
        ),
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: wide ? AppSpaceTokens.s16 : 0,
          ),
          child: _rest(context),
        ),
      ],
    );
  }

  Widget _rest(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      const SizedBox(height: AppSpaceTokens.s12),
      const LiveBar(width: 220, height: 20),
      const SizedBox(height: AppSpaceTokens.s8),
      const LiveBar(width: 160, height: 14),
      const SizedBox(height: AppSpaceTokens.s24),
      // The iPad page as it loads: the Runways and Events chips, then rows
      // in the loaded page's one column of event rows.
      if (LiveLayout.wide(context)) ...<Widget>[
        const Row(
          spacing: AppSpaceTokens.s8,
          children: <Widget>[
            LiveBar(width: 92, height: 40, radius: 20),
            LiveBar(width: 76, height: 40, radius: 20),
          ],
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        const StreamColumn(
          child: Column(children: <Widget>[_EventRowBar(), _EventRowBar()]),
        ),
      ] else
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
    ],
  );
}

/// One loading event row: the date block, two lines and the thumbnail, at
/// the loaded row's size.
class _EventRowBar extends StatelessWidget {
  const _EventRowBar();

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s8),
    child: Row(
      spacing: AppSpaceTokens.s8,
      children: <Widget>[
        const LiveBar(width: 44, height: 48, radius: 12),
        Expanded(
          child: LayoutBuilder(
            builder: (context, cell) => Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                LiveBar(width: cell.maxWidth * 0.8, height: 14),
                LiveBar(width: cell.maxWidth * 0.5, height: 12),
              ],
            ),
          ),
        ),
        const SizedBox(width: AppSpaceTokens.s4),
        const LiveBar(width: 56, height: 56, radius: 12),
      ],
    ),
  );
}
