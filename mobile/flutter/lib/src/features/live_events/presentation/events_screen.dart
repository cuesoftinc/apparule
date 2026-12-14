import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_children_view.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/chip_row.dart';
import 'package:apparule/src/core/ui/event_card.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/rsvp_control.dart' hide Rsvp;
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_week_screen.dart';
import 'package:apparule/src/features/live_events/presentation/live_format.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart';
import 'package:apparule/src/features/live_events/presentation/live_panes.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Events (Figma 419:11939): All, This Week and one chip per city; the next
/// event large with its RSVP pills, then the rest as rows. Hosts see Host.
class EventsScreen extends ConsumerStatefulWidget {
  const EventsScreen({super.key});

  @override
  ConsumerState<EventsScreen> createState() => _EventsScreenState();
}

class _EventsScreenState extends ConsumerState<EventsScreen> {
  /// 0 is All, 1 is This Week, then one index per city.
  int _filter = 0;
  final Map<String, Event> _updated = <String, Event>{};

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final events = ref.watch(eventsListProvider);
    final access = ref.watch(hostAccessProvider);
    return LivePage(
      title: l10n.eventsTitle,
      trailing: access != null && access.events
          ? AppHeaderAction(
              label: l10n.eventsHost,
              onPressed: () =>
                  unawaited(const MyEventsRoute().push<void>(context)),
            )
          : null,
      body: switch (events) {
        AsyncValue(:final value?) when value.items.isEmpty && !value.hasMore =>
          LiveStateView.empty(
            icon: AppIcons.calendar,
            title: l10n.eventsEmptyTitle,
            body: l10n.eventsEmptyBody,
            actionLabel: l10n.eventsEmptyAction,
            onAction: () =>
                unawaited(const FashionWeeksRoute().push<void>(context)),
          ),
        AsyncValue(:final value?) => _list(context, value),
        AsyncError() => LiveLoadFailed(
          title: l10n.eventsErrorTitle,
          onRetry: () => ref.invalidate(eventsListProvider),
        ),
        _ => const _EventsSkeleton(),
      },
    );
  }

  Widget _list(BuildContext context, PagedState<Event> page) {
    final l10n = context.l10n;
    final notifier = ref.read(eventsListProvider.notifier);
    final all = page.items;
    final cities = <String>{
      for (final e in all)
        if (e.city.isNotEmpty) e.city,
    }.toList()..sort();
    final index = _filter.clamp(0, cities.length + 1);
    final now = ref.watch(clockProvider)();
    final events = <Event>[
      for (final raw in all)
        if (_matches(_updated[raw.id] ?? raw, index, cities, now))
          _updated[raw.id] ?? raw,
    ];
    // The detail beside the list follows the filter.
    LiveListShown.report(context, <String>[for (final e in events) e.id]);
    final chips = ChipRow.filter(
      labels: <String>[l10n.eventsFilterAll, l10n.eventsFilterWeek, ...cities],
      selected: <int>{index},
      onToggle: (i) => setState(() => _filter = i),
    );
    if (events.isEmpty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          chips,
          Expanded(
            child: page.hasMore
                ? PagedFillMore<Event>(
                    state: page,
                    notifier: notifier,
                    skeleton: const EventRowsSkeleton(),
                  )
                : LiveStateView.empty(
                    icon: AppIcons.calendar,
                    title: l10n.eventsNoMatchTitle,
                    body: l10n.eventsNoMatchBody,
                    actionLabel: l10n.eventsNoMatchAction,
                    onAction: () => setState(() => _filter = 0),
                  ),
          ),
        ],
      );
    }
    final first = events.first;
    return PagedChildrenView<Event>(
      state: page,
      notifier: notifier,
      skeleton: const EventRowsFooterSkeleton(),
      children: <Widget>[
        chips,
        const SizedBox(height: AppSpaceTokens.s12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
          child: LiveCardBox(
            child: EventCard(
              title: first.title,
              month: liveMonth(first.startsAt),
              day: '${first.startsAt.day}',
              meta:
                  '${first.place} · ${liveDay(first.startsAt)}, '
                  '${liveTime(first.startsAt).replaceAll(':00', '')}',
              goingLabel: l10n.eventsGoing('${first.going}'),
              cover: livePicture(first.coverAsset, width: ImageWidth.card),
              trailing: first.status == EventStatus.upcoming
                  ? RsvpControl(
                      value: rsvpToControl(first.rsvp),
                      onChanged: (v) => _rsvp(first, rsvpFromControl(v)),
                    )
                  : null,
              onPressed: () => openLiveEvent(context, first.id),
              selected: LiveListPane.selectedOf(context) == first.id,
            ),
          ),
        ),
        const SizedBox(height: AppSpaceTokens.s16),
        ...eventRowsLayout(context, <Widget>[
          for (final e in events.skip(1)) EventRowCard(event: e),
        ], grid: eventGrid(context)),
      ],
    );
  }

  bool _matches(Event e, int index, List<String> cities, DateTime now) {
    if (index == 0) return true;
    if (index == 1) {
      return !e.startsAt.isBefore(now) &&
          e.startsAt.isBefore(now.add(const Duration(days: 7)));
    }
    return e.city == cities[index - 2];
  }

  Future<void> _rsvp(Event event, Rsvp value) async {
    final before = _updated[event.id];
    setState(() => _updated[event.id] = event.copyWith(rsvp: value));
    await runAction(
      context,
      () async {
        final saved = await ref
            .read(eventRepositoryProvider)
            .rsvp(event.id, value);
        if (mounted) setState(() => _updated[event.id] = saved);
        ref.invalidate(eventDetailProvider(event.id));
      },
      rollback: () {
        if (!mounted) return;
        setState(() {
          if (before == null) {
            _updated.remove(event.id);
          } else {
            _updated[event.id] = before;
          }
        });
      },
    );
  }
}

/// Whether the event rows stand in a grid: across an iPad page, not in the
/// list pane beside a detail.
bool eventGrid(BuildContext context) =>
    LiveLayout.wide(context) && !LiveLayout.inListPane(context);

/// The Events loading layout, in the loaded page's own layout: the chips,
/// the next event's 3:4 card ([LiveCardBox], on the selected plate beside a
/// detail) and the rows in [eventRowsLayout].
class _EventsSkeleton extends StatelessWidget {
  const _EventsSkeleton();

  @override
  Widget build(BuildContext context) => ListView(
    physics: const NeverScrollableScrollPhysics(),
    padding: appScrollPadding(
      context,
      const EdgeInsets.only(bottom: AppSpaceTokens.s24),
    ),
    children: <Widget>[
      const LiveChipsSkeleton(widths: <double>[38, 86, 72, 72]),
      const SizedBox(height: AppSpaceTokens.s12),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
        child: LiveCardBox(
          child: AppSelectedPlate(
            selected: LiveLayout.inListPane(context),
            child: const EventCardSkeleton(),
          ),
        ),
      ),
      const SizedBox(height: AppSpaceTokens.s16),
      ...eventRowsLayout(context, <Widget>[
        for (var i = 0; i < (eventGrid(context) ? 6 : 4); i++)
          const EventRowSkeleton(),
      ], grid: eventGrid(context)),
    ],
  );
}

/// A page of event rows before it loads, in [eventRowsLayout]: four rows on a
/// phone, six in the iPad grid.
class EventRowsSkeleton extends StatelessWidget {
  const EventRowsSkeleton({super.key});

  @override
  Widget build(BuildContext context) => ListView(
    physics: const NeverScrollableScrollPhysics(),
    padding: appScrollPadding(
      context,
      const EdgeInsets.only(bottom: AppSpaceTokens.s24),
    ),
    children: eventRowsLayout(context, <Widget>[
      for (var i = 0; i < (eventGrid(context) ? 6 : 4); i++)
        const EventRowSkeleton(),
    ], grid: eventGrid(context)),
  );
}

/// The next page of event rows while it loads, drawn under the last row in
/// [eventRowsLayout]: one row on a phone, one row of the iPad grid.
class EventRowsFooterSkeleton extends StatelessWidget {
  const EventRowsFooterSkeleton({super.key});

  @override
  Widget build(BuildContext context) => Column(
    children: eventRowsLayout(context, <Widget>[
      for (var i = 0; i < (eventGrid(context) ? 3 : 1); i++)
        const EventRowSkeleton(),
    ], grid: eventGrid(context)),
  );
}
