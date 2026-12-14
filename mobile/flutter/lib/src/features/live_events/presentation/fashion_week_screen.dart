import 'dart:async' show unawaited;

import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_children_view.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/chip_row.dart';
import 'package:apparule/src/core/ui/event_card.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/events_screen.dart'
    show EventRowsFooterSkeleton;
import 'package:apparule/src/features/live_events/presentation/fashion_week_picture_strip.dart';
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
    final events = ref.watch(weekEventsProvider(widget.id));
    return LivePage(
      title: l10n.fashionWeekTitle,
      body: switch (detail) {
        AsyncError(:final error) when isNotFound(error) =>
          LiveStateView.noAccess(
            title: l10n.fashionWeekErrorTitle,
            actionLabel: l10n.fashionWeekEmptyAction,
            onAction: () =>
                unawaited(const FashionWeeksRoute().push<void>(context)),
          ),
        _ when detail.hasError || events.hasError => LiveLoadFailed(
          title: l10n.fashionWeekErrorTitle,
          onRetry: () => ref
            ..invalidate(fashionWeekDetailProvider(widget.id))
            ..invalidate(weekEventsProvider(widget.id)),
        ),
        _ when detail.hasValue && events.hasValue => _body(
          context,
          detail.requireValue,
          events.requireValue,
        ),
        _ => const _WeekSkeleton(),
      },
    );
  }

  Widget _body(
    BuildContext context,
    FashionWeekDetail detail,
    PagedState<Event> page,
  ) {
    final l10n = context.l10n;
    final week = detail.week;
    final empty = page.items.isEmpty && !page.hasMore && detail.runways.isEmpty;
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
          FashionWeekPictureStrip(pictures: week.pictures),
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
    final notifier = ref.read(weekEventsProvider(widget.id).notifier);
    return PagedChildrenView<Event>(
      // The runways chip shows no events to page.
      state: showRunways ? const PagedState<Event>() : page,
      notifier: notifier,
      skeleton: const EventRowsFooterSkeleton(),
      onRefresh: () async {
        ref.invalidate(fashionWeekDetailProvider(widget.id));
        await notifier.refresh();
      },
      children: <Widget>[
        header,
        FashionWeekPictureStrip(pictures: week.pictures),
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
        if (!showRunways && page.items.isNotEmpty)
          ...eventRows(context, page.items),
        if (showRunways &&
            detail.runways.isNotEmpty &&
            page.items.isNotEmpty) ...<Widget>[
          AppSectionHead(
            l10n.fashionWeekEventsHead,
            actionLabel: l10n.liveSeeAll,
            onAction: () => setState(() => _events = true),
          ),
          ...eventRows(context, page.items.take(2).toList()),
        ],
      ],
    );
  }
}

/// The week's head on its own page: the card without a tap, one 3:4 card at
/// its designed width ([LiveCardBox]).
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
    padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
    child: LiveCardBox(
      child: FashionWeekCard(
        name: week.name,
        range: liveDateRange(context.l10n, week.first, week.last),
        place: week.city,
        cover: livePicture(cover, width: ImageWidth.card),
        eventsLabel: counts,
        actionLabel: context.l10n.fashionWeeksViewShows,
        onPressed: null,
      ),
    ),
  );
}

/// Event rows under a heading: one per line on the phone and in a list
/// pane, a grid of rows across an iPad page.
List<Widget> eventRows(BuildContext context, List<Event> events) =>
    eventRowsLayout(context, <Widget>[
      for (final e in events) EventRowCard(event: e),
    ], grid: LiveLayout.wide(context));

/// [rows] laid out as the event rows are, in a grid when [grid] and one per
/// line otherwise: the loaded rows and their skeletons share it.
List<Widget> eventRowsLayout(
  BuildContext context,
  List<Widget> rows, {
  required bool grid,
}) {
  if (!grid) {
    return <Widget>[
      for (final row in rows)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
          child: row,
        ),
    ];
  }
  return <Widget>[
    Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
      child: LayoutBuilder(
        builder: (context, box) => LiveGrid(
          columns: LiveLayout.columns(
            box.maxWidth,
            min: LiveLayout.minEventRow,
            most: 3,
          ),
          children: rows,
        ),
      ),
    ),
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
      meta: eventRowMeta(l10n, event),
      goingLabel: l10n.eventsGoing('${event.going}'),
      cover: livePicture(event.coverAsset, width: ImageWidth.card),
      onPressed: () => openLiveEvent(context, event.id),
      selected: LiveListPane.selectedOf(context) == event.id,
    );
  }
}

/// `Eko Hotel, Lagos · Sat 12 Dec`; an event that has started and not ended
/// says so instead: `Eko Hotel, Lagos · On now · until Sat 26 Dec`.
String eventRowMeta(AppLocalizations l10n, Event event, {DateTime? now}) {
  final place = event.place;
  final day = eventWhen(l10n, event, now: now);
  return place.isEmpty ? day : '$place · $day';
}

/// `Landmark Centre, Lagos · Sat 12 Dec`, or `… · On now · until Sat 26 Dec`
/// while the event is running (as a ticket or an invite names it).
String eventSummaryMeta(
  AppLocalizations l10n,
  EventSummary event, {
  DateTime? now,
}) {
  final day = eventWhenAt(l10n, event.startsAt, event.endsAt, now: now);
  return event.place.isEmpty ? day : '${event.place} · $day';
}

/// When an event is: its start day, or `On now · until Sat 26 Dec` while a
/// multi-day event is running (its start date alone reads as past).
String eventWhen(
  AppLocalizations l10n,
  Event event, {
  DateTime? now,
  bool withTime = false,
}) => eventWhenAt(
  l10n,
  event.startsAt,
  event.endsAt,
  now: now,
  withTime: withTime,
);

/// [eventWhen] for an event known only by its times, as a ticket or an
/// invite names it.
String eventWhenAt(
  AppLocalizations l10n,
  DateTime startsAt,
  DateTime? endsAt, {
  DateTime? now,
  bool withTime = false,
}) {
  final at = now ?? DateTime.now();
  if (endsAt != null && !at.isBefore(startsAt) && at.isBefore(endsAt)) {
    return l10n.eventOnNowUntil(liveDay(endsAt));
  }
  final day = liveDay(startsAt);
  return withTime ? '$day, ${liveTime(startsAt).replaceAll(':00', '')}' : day;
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

/// The week page's loading layout: the week's own card, the Runways and
/// Events chips and the first row of runway tiles, in the loaded page's
/// layout widgets.
class _WeekSkeleton extends StatelessWidget {
  const _WeekSkeleton();

  @override
  Widget build(BuildContext context) => ListView(
    physics: const NeverScrollableScrollPhysics(),
    padding: appScrollPadding(
      context,
      const EdgeInsets.only(bottom: AppSpaceTokens.s24),
    ),
    children: const <Widget>[
      Padding(
        padding: EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
        child: LiveCardBox(child: FashionWeekCardSkeleton()),
      ),
      FashionWeekPictureStripSkeleton(),
      SizedBox(height: AppSpaceTokens.s16),
      LiveChipsSkeleton(widths: <double>[78, 66]),
      SizedBox(height: AppSpaceTokens.s12),
      RunwayTilesSkeleton(),
    ],
  );
}
