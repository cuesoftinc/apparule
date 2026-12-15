import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_children_view.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/chip_row.dart';
import 'package:apparule/src/core/ui/event_card.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/events_screen.dart'
    show EventRowsFooterSkeleton, EventRowsSkeleton, eventGrid;
import 'package:apparule/src/features/live_events/presentation/fashion_week_screen.dart';
import 'package:apparule/src/features/live_events/presentation/live_format.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The host's own events in three chips: Drafts, Published and Past (ended
/// or cancelled), each a list of event rows that open the event. New Event
/// sits in the header.
class MyEventsScreen extends ConsumerStatefulWidget {
  const MyEventsScreen({super.key});

  @override
  ConsumerState<MyEventsScreen> createState() => _MyEventsScreenState();
}

class _MyEventsScreenState extends ConsumerState<MyEventsScreen> {
  /// 0 Drafts, 1 Published, 2 Past.
  int _tab = 1;

  static bool _inTab(Event e, int tab) => switch (tab) {
    0 => e.status == EventStatus.draft,
    1 => e.status == EventStatus.upcoming || e.status == EventStatus.live,
    _ => e.status == EventStatus.ended || e.status == EventStatus.cancelled,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final events = ref.watch(myEventsProvider);
    final access = ref.watch(hostAccessProvider);
    final denied = access != null && !access.events;
    return LivePage(
      title: l10n.organiserMyEventsTitle,
      trailing: denied
          ? null
          : AppHeaderAction(
              label: l10n.organiserMyEventsNew,
              onPressed: () =>
                  unawaited(const EventCreateRoute().push<void>(context)),
            ),
      body: denied
          ? LiveStateView.noAccess(
              title: l10n.eventCreateNoAccessTitle,
              body: l10n.eventCreateNoAccessBody,
              actionLabel: l10n.eventCreateNoAccessAction,
              onAction: () =>
                  unawaited(const EventsRoute().push<void>(context)),
            )
          : switch (events) {
              AsyncValue(:final value?) => _list(context, value),
              AsyncError() => LiveLoadFailed(
                title: l10n.eventsErrorTitle,
                onRetry: () => ref.invalidate(myEventsProvider),
              ),
              _ => const _MyEventsSkeleton(),
            },
    );
  }

  Widget _list(BuildContext context, PagedState<Event> page) {
    final l10n = context.l10n;
    final notifier = ref.read(myEventsProvider.notifier);
    final shown = <Event>[
      for (final e in page.items)
        if (_inTab(e, _tab)) e,
    ];
    // Past reads newest first; the others soonest first.
    if (_tab == 2) shown.sort((a, b) => b.startsAt.compareTo(a.startsAt));
    final chips = ChipRow.filter(
      labels: <String>[
        l10n.organiserMyEventsDrafts,
        l10n.organiserMyEventsPublished,
        l10n.organiserMyEventsPast,
      ],
      selected: <int>{_tab},
      onToggle: (i) => setState(() => _tab = i),
    );
    if (shown.isEmpty && page.hasMore) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          chips,
          Expanded(
            child: PagedFillMore<Event>(
              state: page,
              notifier: notifier,
              skeleton: const EventRowsSkeleton(),
            ),
          ),
        ],
      );
    }
    if (shown.isEmpty) {
      final (title, body) = switch (_tab) {
        0 => (l10n.organiserDraftsEmptyTitle, l10n.organiserDraftsEmptyBody),
        1 => (
          l10n.organiserPublishedEmptyTitle,
          l10n.organiserPublishedEmptyBody,
        ),
        _ => (l10n.organiserPastEmptyTitle, l10n.organiserPastEmptyBody),
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          chips,
          Expanded(
            child: LiveStateView.empty(
              icon: AppIcons.calendar,
              title: title,
              body: body,
              actionLabel: _tab == 2 ? null : l10n.organiserMyEventsNew,
              onAction: () =>
                  unawaited(const EventCreateRoute().push<void>(context)),
            ),
          ),
        ],
      );
    }
    return PagedChildrenView<Event>(
      state: page,
      notifier: notifier,
      skeleton: const EventRowsFooterSkeleton(),
      children: <Widget>[
        chips,
        const SizedBox(height: AppSpaceTokens.s12),
        ...eventRowsLayout(context, <Widget>[
          for (final e in shown) _HostEventRow(event: e),
        ], grid: eventGrid(context)),
      ],
    );
  }
}

/// One of the host's events as a row: its date, title, place and its state
/// (Draft, Cancelled, Ended or the going count).
class _HostEventRow extends StatelessWidget {
  const _HostEventRow({required this.event});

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
      goingLabel: switch (event.status) {
        EventStatus.draft => l10n.organiserStatusDraft,
        EventStatus.cancelled => l10n.organiserStatusCancelled,
        EventStatus.ended => l10n.organiserStatusEnded,
        _ => l10n.eventsGoing('${event.going}'),
      },
      cover: livePicture(event.coverAsset, width: ImageWidth.card),
      onPressed: () => unawaited(EventRoute(id: event.id).push<void>(context)),
    );
  }
}

/// My Events while it loads: the chips and the rows of the loaded page.
class _MyEventsSkeleton extends StatelessWidget {
  const _MyEventsSkeleton();

  @override
  Widget build(BuildContext context) => ListView(
    physics: const NeverScrollableScrollPhysics(),
    padding: appScrollPadding(
      context,
      const EdgeInsets.only(bottom: AppSpaceTokens.s24),
    ),
    children: <Widget>[
      const LiveChipsSkeleton(widths: <double>[64, 86, 56]),
      const SizedBox(height: AppSpaceTokens.s12),
      ...eventRowsLayout(context, <Widget>[
        for (var i = 0; i < (eventGrid(context) ? 6 : 4); i++)
          const EventRowSkeleton(),
      ], grid: eventGrid(context)),
    ],
  );
}
