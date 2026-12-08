import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/chip_row.dart';
import 'package:apparule/src/core/ui/event_card.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/rsvp_control.dart' hide Rsvp;
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_week_screen.dart';
import 'package:apparule/src/features/live_events/presentation/live_format.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart';
import 'package:apparule/src/features/live_events/presentation/live_panes.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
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
    final viewer = ref.watch(signedInViewerProvider).value;
    return LivePage(
      title: l10n.eventsTitle,
      trailing: viewer != null && viewer.canHostEvents
          ? AppHeaderAction(
              label: l10n.eventsHost,
              onPressed: () =>
                  unawaited(const EventCreateRoute().push<void>(context)),
            )
          : null,
      body: switch (events) {
        AsyncValue(:final value?) when value.isEmpty => LiveStateView.empty(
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

  Widget _list(BuildContext context, List<Event> all) {
    final l10n = context.l10n;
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
            child: LiveStateView.empty(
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
    return ListView(
      padding: appScrollPadding(
        context,
        const EdgeInsets.only(bottom: AppSpaceTokens.s24),
      ),
      children: <Widget>[
        chips,
        const SizedBox(height: AppSpaceTokens.s12),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
          child: EventCard(
            title: first.title,
            month: liveMonth(first.startsAt),
            day: '${first.startsAt.day}',
            meta:
                '${first.place} · ${liveDay(first.startsAt)}, '
                '${liveTime(first.startsAt).replaceAll(':00', '')}',
            goingLabel: l10n.eventsGoing('${first.going}'),
            cover: livePicture(first.coverAsset),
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
        const SizedBox(height: AppSpaceTokens.s16),
        if (LiveLayout.wide(context) && !LiveLayout.inListPane(context))
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
            child: LayoutBuilder(
              builder: (context, box) => LiveGrid(
                columns: LiveLayout.columns(
                  box.maxWidth,
                  min: LiveLayout.minEventRow,
                  most: 3,
                ),
                children: <Widget>[
                  for (final e in events.skip(1)) EventRowCard(event: e),
                ],
              ),
            ),
          )
        else
          for (final e in events.skip(1))
            Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpaceTokens.s16,
              ),
              child: EventRowCard(event: e),
            ),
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

class _EventsSkeleton extends StatelessWidget {
  const _EventsSkeleton();

  @override
  Widget build(BuildContext context) =>
      LiveLayout.wide(context) && !LiveLayout.inListPane(context)
      ? const _WideEventsSkeleton()
      : _phone(context);

  Widget _phone(BuildContext context) => ListView(
    physics: const NeverScrollableScrollPhysics(),
    padding: const EdgeInsets.all(AppSpaceTokens.s16),
    children: <Widget>[
      // The iPad list pane shows the page's All, This Week and city chips,
      // as many as stand whole in the pane (none cut at its edge); the
      // phone keeps its drawing.
      if (LiveLayout.wide(context))
        LayoutBuilder(
          builder: (context, box) {
            const widths = <double>[44, 92, 92, 72];
            final shown = <double>[];
            var used = 0.0;
            for (final w in widths) {
              final next = used + (shown.isEmpty ? 0 : AppSpaceTokens.s8) + w;
              if (next > box.maxWidth) break;
              shown.add(w);
              used = next;
            }
            return Row(
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                for (final w in shown)
                  LiveBar(width: w, height: 40, radius: 20),
              ],
            );
          },
        )
      else
        const Row(
          spacing: AppSpaceTokens.s8,
          children: <Widget>[
            LiveBar(width: 44, height: 40, radius: 20),
            LiveBar(width: 92, height: 40, radius: 20),
            LiveBar(width: 92, height: 40, radius: 20),
          ],
        ),
      const SizedBox(height: AppSpaceTokens.s12),
      // Beside a detail the first event is the open one: its card stands on
      // the selected plate, as it will once loaded.
      AppSelectedPlate(
        selected: LiveLayout.inListPane(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            LayoutBuilder(
              builder: (context, box) =>
                  LiveBar(width: box.maxWidth, height: 190, radius: 16),
            ),
            const SizedBox(height: AppSpaceTokens.s12),
            const LiveBar(width: 200, height: 18),
            const SizedBox(height: AppSpaceTokens.s8),
            const LiveBar(width: 120, height: 14),
          ],
        ),
      ),
      const SizedBox(height: AppSpaceTokens.s24),
      for (var i = 0; i < 4; i++)
        const Padding(
          padding: EdgeInsets.only(bottom: AppSpaceTokens.s16),
          child: Row(
            spacing: AppSpaceTokens.s12,
            children: <Widget>[
              LiveBar(width: 56, height: 56, radius: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpaceTokens.s8,
                children: <Widget>[
                  LiveBar(width: 220, height: 14),
                  LiveBar(width: 140, height: 12),
                ],
              ),
            ],
          ),
        ),
    ],
  );
}

/// The iPad loading layout: the chips, the next event's card across the
/// page and the rest as a grid of rows.
class _WideEventsSkeleton extends StatelessWidget {
  const _WideEventsSkeleton();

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
          LiveBar(width: 72, height: 40, radius: 20),
        ],
      ),
      const SizedBox(height: AppSpaceTokens.s12),
      LayoutBuilder(
        builder: (context, box) => LiveBar(
          width: box.maxWidth,
          height: box.maxWidth * 190 / 353,
          radius: 16,
        ),
      ),
      const SizedBox(height: AppSpaceTokens.s12),
      const LiveBar(width: 200, height: 18),
      const SizedBox(height: AppSpaceTokens.s8),
      const LiveBar(width: 120, height: 14),
      const SizedBox(height: AppSpaceTokens.s24),
      LayoutBuilder(
        builder: (context, box) {
          final columns = LiveLayout.columns(
            box.maxWidth,
            min: LiveLayout.minEventRow,
            most: 3,
          );
          final w = LiveLayout.cell(box.maxWidth, columns);
          Widget row() => Padding(
            padding: const EdgeInsets.only(bottom: AppSpaceTokens.s16),
            child: SizedBox(
              width: w,
              child: Row(
                spacing: AppSpaceTokens.s12,
                children: <Widget>[
                  const LiveBar(width: 56, height: 56, radius: 12),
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
                ],
              ),
            ),
          );
          return Wrap(
            spacing: LiveLayout.gridGap,
            children: <Widget>[for (var i = 0; i < columns * 2; i++) row()],
          );
        },
      ),
    ],
  );
}
