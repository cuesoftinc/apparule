import 'dart:async' show unawaited;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_children_view.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/event_card.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/events_screen.dart'
    show eventGrid;
import 'package:apparule/src/features/live_events/presentation/fashion_week_screen.dart';
import 'package:apparule/src/features/live_events/presentation/live_format.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// My Tickets: one row per ticket the viewer bought, its event and its entry
/// code; a row opens the event.
class MyTicketsScreen extends ConsumerWidget {
  const MyTicketsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final tickets = ref.watch(myTicketsProvider);
    return LivePage(
      title: l10n.ticketMineTitle,
      body: Builder(
        builder: (context) => switch (tickets) {
          AsyncValue(:final value?)
              when value.items.isEmpty && !value.hasMore =>
            LiveStateView.empty(
              icon: AppIcons.calendar,
              title: l10n.ticketMineEmptyTitle,
              body: l10n.ticketMineEmptyBody,
              actionLabel: l10n.ticketMineEmptyAction,
              onAction: () =>
                  unawaited(const EventsRoute().push<void>(context)),
            ),
          AsyncValue(:final value?) => PagedChildrenView<MyTicket>(skeleton: const SizedBox(),
            state: value,
            notifier: ref.read(myTicketsProvider.notifier),
            children: eventRowsLayout(context, <Widget>[
              for (final t in value.items) TicketRow(ticket: t),
            ], grid: eventGrid(context)),
          ),
          AsyncError() => LiveLoadFailed(
            title: l10n.eventsErrorTitle,
            onRetry: () => ref.invalidate(myTicketsProvider),
          ),
          _ => const _TicketsSkeleton(),
        },
      ),
    );
  }
}

/// One ticket as an event row whose last line is the entry code.
class TicketRow extends StatelessWidget {
  const TicketRow({required this.ticket, super.key});

  final MyTicket ticket;

  @override
  Widget build(BuildContext context) {
    final event = ticket.event;
    return EventCard(
      layout: EventCardLayout.row,
      title: event.title,
      month: liveMonth(event.startsAt),
      day: '${event.startsAt.day}',
      meta:
          '${event.place.isEmpty ? '' : '${event.place} · '}'
          '${liveDay(event.startsAt)}',
      goingLabel: context.l10n.ticketCode(ticket.ticket.code),
      cover: livePicture(event.coverAsset),
      onPressed: () => unawaited(EventRoute(id: event.id).push<void>(context)),
    );
  }
}

class _TicketsSkeleton extends StatelessWidget {
  const _TicketsSkeleton();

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
