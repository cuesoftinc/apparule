import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_children_view.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/event_card.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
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

/// The designer's invites to event line-ups: each an event row with the
/// host's message and Accept and Decline while it waits for an answer.
class EventInviteInboxScreen extends ConsumerWidget {
  const EventInviteInboxScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final invites = ref.watch(myInvitesProvider);
    return LivePage(
      title: l10n.inviteInboxTitle,
      body: Builder(
        builder: (context) => switch (invites) {
          AsyncValue(:final value?)
              when value.items.isEmpty && !value.hasMore =>
            LiveStateView.empty(
              icon: AppIcons.calendar,
              title: l10n.inviteInboxEmptyTitle,
              body: l10n.inviteInboxEmptyBody,
              actionLabel: l10n.inviteInboxEmptyAction,
              onAction: () =>
                  unawaited(const EventsRoute().push<void>(context)),
            ),
          AsyncValue(:final value?) => PagedChildrenView<EventInvite>(skeleton: const SizedBox(),
            state: value,
            notifier: ref.read(myInvitesProvider.notifier),
            children: <Widget>[
              ...eventRowsLayout(context, <Widget>[
                for (final i in value.items) InviteCard(invite: i),
              ], grid: eventGrid(context)),
            ],
          ),
          AsyncError() => LiveLoadFailed(
            title: l10n.eventsErrorTitle,
            onRetry: () => ref.invalidate(myInvitesProvider),
          ),
          _ => const _InboxSkeleton(),
        },
      ),
    );
  }
}

/// One invite: its event as a row, the host's message, then Accept and
/// Decline (or the answer given).
class InviteCard extends ConsumerWidget {
  const InviteCard({required this.invite, super.key});

  final EventInvite invite;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final event = invite.event;
    if (event == null) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        EventCard(
          layout: EventCardLayout.row,
          title: event.title,
          month: liveMonth(event.startsAt),
          day: '${event.startsAt.day}',
          meta: eventSummaryMeta(event),
          goingLabel: event.host == null
              ? null
              : l10n.inviteFrom(event.host!.displayName),
          cover: livePicture(event.coverAsset),
          onPressed: () =>
              unawaited(EventRoute(id: event.id).push<void>(context)),
        ),
        if (invite.message.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpaceTokens.s8),
            child: Text(
              invite.message,
              style: type.body.copyWith(color: colors.textSecondary),
            ),
          ),
        if (invite.state == InviteState.pending)
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpaceTokens.s8),
            child: Row(
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                Button(
                  label: l10n.inviteAccept,
                  size: ButtonSize.sm,
                  onPressed: () => unawaited(_answer(context, ref, true)),
                ),
                Button(
                  label: l10n.inviteDecline,
                  kind: ButtonKind.secondary,
                  size: ButtonSize.sm,
                  onPressed: () => unawaited(_answer(context, ref, false)),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _answer(BuildContext context, WidgetRef ref, bool accept) async {
    final repo = ref.read(eventRepositoryProvider);
    final joined = context.l10n.inviteJoined;
    final done = await runAction(context, () async {
      if (accept) {
        await repo.acceptInvite(invite.id);
      } else {
        await repo.declineInvite(invite.id);
      }
      ref
        ..invalidate(myInvitesProvider)
        ..invalidate(eventsListProvider);
      if (invite.event != null) {
        ref.invalidate(eventDetailProvider(invite.event!.id));
      }
    });
    if (done && accept && context.mounted) showAppToast(context, joined);
  }
}

/// `Landmark Centre, Lagos · Sat 12 Dec`.
String eventSummaryMeta(EventSummary event) {
  final day = liveDay(event.startsAt);
  return event.place.isEmpty ? day : '${event.place} · $day';
}

class _InboxSkeleton extends StatelessWidget {
  const _InboxSkeleton();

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
