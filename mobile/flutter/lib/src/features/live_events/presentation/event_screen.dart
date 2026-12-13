import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/media_fill.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/event_header.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/person_row.dart';
import 'package:apparule/src/core/ui/rsvp_control.dart' hide Rsvp;
import 'package:apparule/src/core/ui/share_origin.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_parts.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/event_calendar.dart';
import 'package:apparule/src/features/live_events/presentation/live_format.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/live_events/presentation/ticket_checkout_sheet.dart';
import 'package:apparule/src/features/orders/presentation/order_action_sheets.dart'
    show showOrderConfirmSheet;
import 'package:apparule/src/features/press/presentation/event_press_screen.dart';
import 'package:apparule/src/features/profile/data/roles_repository.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:apparule/src/routing/leave_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Event (Figma 419:9794 and its Live, Ended, Cancelled, Loading, Error and
/// No Access frames): the cover, date, title and host, when and where, the
/// RSVP pills, a banner for a live, ended or cancelled event, About, the host
/// with Follow, and one action at the foot.
class EventScreen extends ConsumerStatefulWidget {
  const EventScreen({required this.id, super.key});

  final String id;

  @override
  ConsumerState<EventScreen> createState() => _EventScreenState();
}

class _EventScreenState extends ConsumerState<EventScreen> {
  Rsvp? _rsvp;
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final event = ref.watch(eventDetailProvider(widget.id));
    return Scaffold(
      backgroundColor: liveGround(context),
      body: SafeArea(
        bottom: false,
        child: switch (event) {
          AsyncValue(:final value?) => _page(context, value),
          AsyncError(:final error)
              when isNotFound(error) || isNoAccess(error) =>
            _Plain(
              title: l10n.eventTitle,
              child: LiveStateView.noAccess(
                title: l10n.eventNoAccessTitle,
                body: l10n.eventNoAccessBody,
                actionLabel: l10n.eventNoAccessAction,
                onAction: () =>
                    unawaited(const EventsRoute().push<void>(context)),
              ),
            ),
          AsyncError() => _Plain(
            title: l10n.eventTitle,
            child: LiveLoadFailed(
              title: l10n.eventErrorTitle,
              onRetry: () => ref.invalidate(eventDetailProvider(widget.id)),
            ),
          ),
          _ => const _EventSkeleton(),
        },
      ),
    );
  }

  Widget _page(BuildContext context, Event event) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final rsvp = _rsvp ?? event.rsvp;
    final starts = event.startsAt;
    final status = event.status;
    final liveOn = ref.capabilityOn(Capability.live);
    // No live on this deployment: the time line states when it started and
    // says nothing about a stream.
    final timeLine = switch (status) {
      EventStatus.live when liveOn => l10n.eventLiveWhen(liveTime(starts)),
      EventStatus.ended => l10n.eventEndedWhen(
        liveDayYear(starts),
        liveTime(event.endsAt ?? starts),
      ),
      _ => liveDayTime(starts),
    };
    final goingLabel = switch (status) {
      EventStatus.ended => l10n.eventWent(formatCount(event.going)),
      EventStatus.cancelled => l10n.eventHadSaidGoing(formatCount(event.going)),
      _ => l10n.eventGoingInterested(
        formatCount(event.going),
        formatCount(event.interested),
      ),
    };
    final overlay = ref.watch(followGraphControllerProvider);
    final follows = overlay[event.host] ?? event.hostFollowed;
    final banner = switch (status) {
      EventStatus.live when !liveOn => const SizedBox.shrink(),
      EventStatus.live => AppBannerRow(
        icon: AppIcons.bell,
        title: l10n.eventLiveBannerTitle,
        message: l10n.eventLiveBannerBody,
      ),
      EventStatus.ended => AppBannerRow(
        icon: AppIcons.bell,
        title: l10n.eventEndedBannerTitle,
        message: l10n.eventEndedBannerBody,
      ),
      EventStatus.cancelled => AppBannerRow(
        tone: BannerTone.error,
        icon: AppIcons.alertCircle,
        title: l10n.eventCancelledBannerTitle,
        message: l10n.eventCancelledBannerBody(event.hostName),
      ),
      EventStatus.draft => AppBannerRow(
        icon: AppIcons.lock,
        title: l10n.organiserDraftBannerTitle,
        message: l10n.organiserDraftBannerBody,
      ),
      EventStatus.upcoming => const SizedBox.shrink(),
    };
    final (
      String actionLabel,
      ButtonKind actionKind,
      VoidCallback? action,
    ) = switch (status) {
      // No live on this deployment: nothing to watch, so the foot offers
      // the other events instead.
      EventStatus.live when !liveOn => (
        l10n.eventFindOthers,
        ButtonKind.secondary,
        () => unawaited(const EventsRoute().push<void>(context)),
      ),
      EventStatus.live => (
        l10n.eventWatchLive,
        ButtonKind.primary,
        event.liveId == null
            ? null
            : () => unawaited(
                LiveViewerRoute(id: event.liveId!).push<void>(context),
              ),
      ),
      EventStatus.ended => (
        l10n.eventWatchReplay,
        ButtonKind.primary,
        () => unawaited(
          event.liveId == null
              ? const RunwaysRoute().push<void>(context)
              : LiveViewerRoute(id: event.liveId!).push<void>(context),
        ),
      ),
      EventStatus.cancelled => (
        l10n.eventFindOthers,
        ButtonKind.secondary,
        () => unawaited(const EventsRoute().push<void>(context)),
      ),
      EventStatus.draft => (
        l10n.organiserPublishEvent,
        ButtonKind.primary,
        _busy ? null : () => unawaited(_publish(event)),
      ),
      EventStatus.upcoming => (
        l10n.eventAddToCalendar,
        ButtonKind.primary,
        _busy ? null : () => unawaited(_addToCalendar(event)),
      ),
    };
    final answer = status == EventStatus.upcoming && !event.isHost
        ? Align(
            alignment: AlignmentDirectional.centerStart,
            child: RsvpControl(
              value: rsvpToControl(rsvp),
              onChanged: (v) => unawaited(_answer(event, rsvpFromControl(v))),
            ),
          )
        : banner;
    final tools = _tools(context, event);
    final Widget about = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          l10n.eventAbout,
          style: type.bodyStrong.copyWith(color: colors.textPrimary),
        ),
        const SizedBox(height: AppSpaceTokens.s12),
        Text(
          event.description,
          style: type.body.copyWith(color: colors.textPrimary),
        ),
      ],
    );
    final Widget? aboutBlock = event.description.isEmpty && event.lineup.isEmpty
        ? null
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              if (event.description.isNotEmpty) about,
              if (event.lineup.isNotEmpty) ...<Widget>[
                if (event.description.isNotEmpty)
                  const SizedBox(height: AppSpaceTokens.s24),
                _Lineup(people: event.lineup),
              ],
            ],
          );
    final Widget host = PersonRow(
      name: event.hostName,
      meta: l10n.eventHostRole(event.city),
      image: livePicture(event.hostAvatarAsset),
      followLabel: l10n.eventFollow,
      followingLabel: l10n.eventFollowing,
      following: event.isHost || !event.hostIsDesigner ? null : follows,
      onPressed: () => unawaited(
        PublicProfileRoute(username: event.host).push<void>(context),
      ),
      onFollowTap: () => unawaited(
        runAction(
          context,
          () => ref
              .read(followGraphControllerProvider.notifier)
              .setFollow(event.host, follow: !follows),
        ),
      ),
    );
    final Widget button = Button(
      label: actionLabel,
      kind: actionKind,
      expand: true,
      onPressed: action,
    );
    final editEvent =
        event.isHost &&
        (event.status == EventStatus.draft ||
            event.status == EventStatus.upcoming);
    final onMore = event.isHost
        ? (editEvent
              ? () => unawaited(
                  EventEditRoute(id: event.id).push<void>(context),
                )
              : null)
        : () => unawaited(_report(event));
    final moreLabel = editEvent
        ? l10n.organiserEditEvent
        : l10n.reportMoreLabel;
    final moreIcon = editEvent ? AppIcons.edit : AppIcons.more;
    if (LiveLayout.wide(context)) {
      return _WideEvent(
        cover: EventCover(
          cover: livePicture(event.coverAsset),
          onBack: PaneBack.inPane(context) ? null : () => leaveScreen(context),
          backLabel: l10n.liveBack,
          onMore: onMore,
          moreLabel: moreLabel,
          moreIcon: moreIcon,
        ),
        info: EventHeaderInfo(
          title: event.title,
          month: liveMonth(starts),
          day: '${starts.day}',
          hostedBy: l10n.eventHostedBy(event.hostName),
          timeLine: timeLine,
          venueLine: event.place,
          goingLabel: goingLabel,
        ),
        answer: answer,
        attendees: tools,
        about: aboutBlock,
        host: event.host.isNotEmpty ? host : null,
        action: button,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: ListView(
            padding: EdgeInsets.zero,
            children: <Widget>[
              EventHeader(
                title: event.title,
                month: liveMonth(starts),
                day: '${starts.day}',
                hostedBy: l10n.eventHostedBy(event.hostName),
                timeLine: timeLine,
                venueLine: event.place,
                goingLabel: goingLabel,
                cover: livePicture(event.coverAsset),
                onBack: () => leaveScreen(context),
                backLabel: l10n.liveBack,
                onMore: onMore,
                moreLabel: moreLabel,
                moreIcon: moreIcon,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s16,
                  0,
                ),
                child: answer,
              ),
              if (tools != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpaceTokens.s16,
                    AppSpaceTokens.s12,
                    AppSpaceTokens.s16,
                    0,
                  ),
                  child: tools,
                ),
              if (aboutBlock != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpaceTokens.s16,
                    AppSpaceTokens.s24,
                    AppSpaceTokens.s16,
                    0,
                  ),
                  child: aboutBlock,
                ),
              if (event.host.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpaceTokens.s16,
                    AppSpaceTokens.s16,
                    AppSpaceTokens.s16,
                    AppSpaceTokens.s16,
                  ),
                  child: host,
                ),
              const SizedBox(height: AppSpaceTokens.s8),
            ],
          ),
        ),
        SafeArea(
          top: false,
          minimum: const EdgeInsets.only(bottom: AppSpaceTokens.s24),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpaceTokens.s16,
              AppSpaceTokens.s8,
              AppSpaceTokens.s16,
              0,
            ),
            child: button,
          ),
        ),
      ],
    );
  }

  /// What sits under the answer: the viewer's invite, the ticket sale for a
  /// guest, and the host's own tools; null when none applies.
  Widget? _tools(BuildContext context, Event event) {
    final l10n = context.l10n;
    final status = event.status;
    final open = status == EventStatus.upcoming || status == EventStatus.live;
    final editable =
        status == EventStatus.draft || status == EventStatus.upcoming;
    // The small buttons hug their labels on the iPad; the phone keeps its
    // drawing.
    Widget hug(Widget button) =>
        LiveLayout.wide(context) ? IntrinsicWidth(child: button) : button;
    final parts = <Widget>[
      if (!event.isHost && event.myInvite?.state == InviteState.pending)
        _InviteCard(
          event: event,
          onAnswer: (accept) => _answerInvite(event, accept),
        ),
      if (showsGuestListRow(event))
        _GuestListRow(
          count: event.going,
          onPressed: () => unawaited(
            EventAttendeesRoute(id: event.id).push<void>(context),
          ),
        ),
      if (!event.isHost && open && event.ticketing != null)
        _TicketBlock(event: event, onGet: () => unawaited(_buy(event))),
      if (!event.isHost && open)
        Wrap(
          spacing: AppSpaceTokens.s8,
          runSpacing: AppSpaceTokens.s8,
          children: <Widget>[
            Button(
              label: l10n.pressKitTitle,
              kind: ButtonKind.secondary,
              size: ButtonSize.sm,
              onPressed: () => unawaited(
                EventPressKitRoute(id: event.id).push<void>(context),
              ),
            ),
            if (ref.watch(myRolesProvider).value?.contains(pressRole) ?? false)
              Button(
                label: l10n.pressRequestPass,
                kind: ButtonKind.secondary,
                size: ButtonSize.sm,
                onPressed: () =>
                    unawaited(requestPressPass(context, ref, event.id)),
              ),
          ].map(hug).toList(),
        ),
      if (event.isHost)
        Wrap(
          spacing: AppSpaceTokens.s8,
          runSpacing: AppSpaceTokens.s8,
          children: <Widget>[
            if (open)
              Button(
                label: l10n.eventViewAttendees,
                kind: ButtonKind.secondary,
                size: ButtonSize.sm,
                onPressed: () => unawaited(
                  EventAttendeesRoute(id: event.id).push<void>(context),
                ),
              ),
            if (status != EventStatus.cancelled)
              Button(
                label: l10n.pressEventTools,
                kind: ButtonKind.secondary,
                size: ButtonSize.sm,
                onPressed: () => unawaited(
                  EventPressRoute(id: event.id).push<void>(context),
                ),
              ),
            if (status != EventStatus.cancelled)
              Button(
                label: l10n.ticketTitle,
                kind: ButtonKind.secondary,
                size: ButtonSize.sm,
                onPressed: () => unawaited(
                  EventTicketsRoute(id: event.id).push<void>(context),
                ),
              ),
            if (editable)
              Button(
                label: l10n.inviteTitle,
                kind: ButtonKind.secondary,
                size: ButtonSize.sm,
                onPressed: () => unawaited(
                  EventInvitesRoute(id: event.id).push<void>(context),
                ),
              ),
            if (editable)
              Button(
                label: status == EventStatus.draft
                    ? l10n.organiserDeleteDraft
                    : l10n.organiserCancelEvent,
                kind: ButtonKind.quietDanger,
                size: ButtonSize.sm,
                onPressed: _busy
                    ? null
                    : () => unawaited(
                        status == EventStatus.draft
                            ? _delete(event)
                            : _cancel(event),
                      ),
              ),
          ].map(hug).toList(),
        ),
    ];
    if (parts.isEmpty) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s12,
      children: parts,
    );
  }

  void _refresh(String id) => ref
    ..invalidate(eventDetailProvider(id))
    ..invalidate(eventsListProvider)
    ..invalidate(myEventsProvider);

  Future<void> _publish(Event event) async {
    setState(() => _busy = true);
    await runAction(context, () async {
      await ref.read(eventRepositoryProvider).publish(event.id);
      _refresh(event.id);
    });
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _cancel(Event event) async {
    final l10n = context.l10n;
    final sure = await showOrderConfirmSheet(
      context,
      title: l10n.organiserCancelTitle,
      body: l10n.organiserCancelBody,
      confirmLabel: l10n.organiserCancelEvent,
      destructive: true,
    );
    if (sure != true || !mounted) return;
    setState(() => _busy = true);
    await runAction(context, () async {
      await ref.read(eventRepositoryProvider).cancel(event.id);
      _refresh(event.id);
    });
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _delete(Event event) async {
    final l10n = context.l10n;
    final sure = await showOrderConfirmSheet(
      context,
      title: l10n.organiserDeleteTitle,
      body: l10n.organiserDeleteBody,
      confirmLabel: l10n.organiserDeleteDraft,
      destructive: true,
    );
    if (sure != true || !mounted) return;
    setState(() => _busy = true);
    final done = await runAction(context, () async {
      await ref.read(eventRepositoryProvider).deleteDraft(event.id);
      ref
        ..invalidate(eventsListProvider)
        ..invalidate(myEventsProvider);
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (done) leaveScreen(context);
  }

  Future<void> _buy(Event event) async {
    await showTicketCheckoutSheet(context, event);
    if (mounted) _refresh(event.id);
  }

  Future<void> _answerInvite(Event event, bool accept) async {
    final invite = event.myInvite;
    if (invite == null) return;
    final repo = ref.read(eventRepositoryProvider);
    await runAction(context, () async {
      if (accept) {
        await repo.acceptInvite(invite.id);
      } else {
        await repo.declineInvite(invite.id);
      }
      ref.invalidate(myInvitesProvider);
      _refresh(event.id);
    });
  }

  // A blocked host's event reads as unavailable, so the page leaves, as after
  // a direct block.
  Future<void> _report(Event event) async {
    final blocked = await showReportSheet(
      context,
      ReportSubject(ReportSubjectKind.event, event.id),
      blockUsername: event.host.isEmpty ? null : event.host,
      blockName: event.hostName,
    );
    if (blocked && mounted) leaveScreen(context);
  }

  Future<void> _answer(Event event, Rsvp value) async {
    final before = _rsvp;
    setState(() => _rsvp = value);
    await runAction(
      context,
      () async {
        await ref.read(eventRepositoryProvider).rsvp(event.id, value);
        ref
          ..invalidate(eventDetailProvider(event.id))
          ..invalidate(eventsListProvider);
        if (mounted) setState(() => _rsvp = null);
      },
      rollback: () {
        if (mounted) setState(() => _rsvp = before);
      },
    );
  }

  Future<void> _addToCalendar(Event event) async {
    setState(() => _busy = true);
    final origin = shareOrigin(context);
    await runAction(
      context,
      () => shareEventCalendar(
        ref.read(eventRepositoryProvider),
        event,
        origin: origin,
      ),
    );
    if (mounted) setState(() => _busy = false);
  }
}

/// The sale line of an event: what it costs and the Get Tickets button.
class _TicketBlock extends StatelessWidget {
  const _TicketBlock({required this.event, required this.onGet});

  final Event event;
  final VoidCallback onGet;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final ticketing = event.ticketing!;
    final soldOut = ticketing.soldOut;
    final price = ticketing.isFree
        ? l10n.ticketFree
        : l10n.ticketFrom(
            formatMoney(ticketing.fromMinor, currency: ticketing.currency),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s8,
      children: <Widget>[
        Text(
          l10n.ticketTitle,
          style: type.bodyStrong.copyWith(color: colors.textPrimary),
        ),
        Text(
          soldOut ? l10n.ticketSoldOutLabel : price,
          style: type.body.copyWith(color: colors.textSecondary),
        ),
        LiveButtonBox(
          child: Button(
            label: soldOut ? l10n.ticketSoldOutButton : l10n.ticketGet,
            kind: ButtonKind.secondary,
            expand: true,
            onPressed: soldOut ? null : onGet,
          ),
        ),
      ],
    );
  }
}

/// The viewer's invite to the event's line-up with Accept and Decline.
class _InviteCard extends StatelessWidget {
  const _InviteCard({required this.event, required this.onAnswer});

  final Event event;
  final ValueChanged<bool> onAnswer;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpaceTokens.s8,
      children: <Widget>[
        AppBannerRow(
          icon: AppIcons.bell,
          title: l10n.inviteBannerTitle,
          message: l10n.inviteBannerBody(event.hostName),
        ),
        Row(
          spacing: AppSpaceTokens.s8,
          children: <Widget>[
            Button(
              label: l10n.inviteAccept,
              size: ButtonSize.sm,
              onPressed: () => onAnswer(true),
            ),
            Button(
              label: l10n.inviteDecline,
              kind: ButtonKind.secondary,
              size: ButtonSize.sm,
              onPressed: () => onAnswer(false),
            ),
          ],
        ),
      ],
    );
  }
}

/// The designers who accepted an invite, as people rows.
class _Lineup extends StatelessWidget {
  const _Lineup({required this.people});

  final List<EventPerson> people;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Text(
          l10n.inviteLineupTitle,
          style: context.appType.bodyStrong.copyWith(
            color: context.appColors.textPrimary,
          ),
        ),
        const SizedBox(height: AppSpaceTokens.s8),
        for (final person in people)
          PersonRow(
            name: person.displayName,
            meta: l10n.inviteLineupMeta,
            image: livePicture(person.avatarAsset),
            followLabel: l10n.eventFollow,
            followingLabel: l10n.eventFollowing,
            onPressed: () => unawaited(
              PublicProfileRoute(username: person.username).push<void>(context),
            ),
          ),
      ],
    );
  }
}

class _Plain extends StatelessWidget {
  const _Plain({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpaceTokens.s8,
          vertical: AppSpaceTokens.s8,
        ),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 44,
              height: 44,
              child: PaneBack.inPane(context)
                  ? null
                  : AppBackButton(
                      semanticLabel: context.l10n.liveBack,
                      onPressed: () => leaveScreen(context),
                    ),
            ),
            Expanded(
              child: Text(
                title,
                textAlign: TextAlign.center,
                style: context.appType.bodyStrong.copyWith(
                  color: context.appColors.textPrimary,
                ),
              ),
            ),
            const SizedBox(width: 44),
          ],
        ),
      ),
      Expanded(child: child),
    ],
  );
}

/// An event page while it loads: the detail pane beside the Events list
/// while the list itself is still loading, so the page keeps its shape.
class EventLoadingPage extends StatelessWidget {
  const EventLoadingPage({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: liveGround(context),
    body: const SafeArea(bottom: false, child: _EventSkeleton()),
  );
}

class _EventSkeleton extends StatelessWidget {
  const _EventSkeleton();

  @override
  Widget build(BuildContext context) =>
      LiveLayout.wide(context) ? _wide(context) : _phone(context);

  /// The iPad loading layout is the loaded page's own layout with grey
  /// blocks for its parts, so the two match.
  Widget _wide(BuildContext context) {
    Widget line(double share, double height) => LayoutBuilder(
      builder: (context, box) =>
          LiveBar(width: box.maxWidth * share, height: height),
    );
    return _WideEvent(
      cover: LayoutBuilder(
        builder: (context, box) =>
            LiveBar(width: box.maxWidth, height: box.maxHeight, radius: 0),
      ),
      info: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          const Row(
            spacing: AppSpaceTokens.s12,
            children: <Widget>[
              LiveBar(width: 44, height: 48, radius: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: AppSpaceTokens.s8,
                  children: <Widget>[
                    LiveBar(width: 220, height: 22),
                    LiveBar(width: 140, height: 14),
                  ],
                ),
              ),
            ],
          ),
          line(0.6, 14),
          line(0.45, 14),
          line(0.5, 14),
        ],
      ),
      answer: const Row(
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          LiveBar(width: 96, height: 32, radius: 16),
          LiveBar(width: 72, height: 32, radius: 16),
        ],
      ),
      attendees: null,
      about: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpaceTokens.s12,
        children: <Widget>[
          const LiveBar(width: 64, height: 16),
          line(1, 14),
          line(0.7, 14),
        ],
      ),
      host: const Padding(
        padding: EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
        child: Row(
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            LiveBar(width: 44, height: 44, round: true),
            Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                LiveBar(width: 120, height: 14),
                LiveBar(width: 80, height: 12),
              ],
            ),
          ],
        ),
      ),
      action: Button(
        label: context.l10n.eventAddToCalendar,
        kind: ButtonKind.secondary,
        expand: true,
        onPressed: null,
      ),
    );
  }

  Widget _phone(BuildContext context) {
    final type = context.appType;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Expanded(
          child: ListView(
            physics: const NeverScrollableScrollPhysics(),
            padding: EdgeInsets.zero,
            children: <Widget>[
              const EventHeaderSkeleton(),
              // The answer: the RSVP pills in their 44 px touch target.
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s16,
                  0,
                ),
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: SizedBox(
                    height: 44,
                    child: Center(
                      child: Skeleton.block(
                        width: 150,
                        height: 32,
                        radius: context.appRadii.pill,
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s24,
                  AppSpaceTokens.s16,
                  0,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    SkeletonTextBar(style: type.bodyStrong, width: 64),
                    const SizedBox(height: AppSpaceTokens.s12),
                    SkeletonParagraph(style: type.body),
                  ],
                ),
              ),
              const Padding(
                padding: EdgeInsets.all(AppSpaceTokens.s16),
                child: SkeletonRow(kind: SkeletonRowKind.person),
              ),
              const SizedBox(height: AppSpaceTokens.s8),
            ],
          ),
        ),
        const SafeArea(
          top: false,
          minimum: EdgeInsets.only(bottom: AppSpaceTokens.s24),
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpaceTokens.s16,
              AppSpaceTokens.s8,
              AppSpaceTokens.s16,
              0,
            ),
            child: SkeletonPillButton(),
          ),
        ),
      ],
    );
  }
}

/// The event cover's height on the iPad: 220 in the detail pane (the
/// iPad Event frame), a band of about a third of the window on its own
/// page.
double eventCoverHeight(BuildContext context) => PaneBack.inPane(context)
    ? 220
    : (MediaQuery.sizeOf(context).height * 0.36)
          .clamp(260.0, 440.0)
          .roundToDouble();

/// An event across an iPad page or detail pane: the cover as a band across
/// the top (a rounded card inside the margins in the detail pane), then
/// the details, the answer, About and the host in one column
/// with the action pinned at the foot, or, on a wide body, the details and
/// the action beside About and the host.
class _WideEvent extends StatelessWidget {
  const _WideEvent({
    required this.cover,
    required this.info,
    required this.answer,
    required this.attendees,
    required this.about,
    required this.host,
    required this.action,
  });

  final Widget cover;
  final Widget info;
  final Widget answer;
  final Widget? attendees;
  final Widget? about;
  final Widget? host;
  final Widget action;

  @override
  Widget build(BuildContext context) {
    final margin = LiveLayout.margin(context);
    return LayoutBuilder(
      builder: (context, box) {
        final two = box.maxWidth - 2 * margin >= LiveLayout.twoColumnMin;
        final details = <Widget>[
          info,
          const SizedBox(height: AppSpaceTokens.s16),
          answer,
          if (attendees case final a?) ...<Widget>[
            const SizedBox(height: AppSpaceTokens.s12),
            a,
          ],
        ];
        final more = <Widget>[
          ?about,
          if (host case final h?) ...<Widget>[
            if (about != null) const SizedBox(height: AppSpaceTokens.s16),
            // The row's own 16 px sides reach past the column, so its
            // avatar lines up with the details (the iPad Event frame).
            LayoutBuilder(
              builder: (context, box) => SizedBox(
                height: MediaQuery.textScalerOf(context).scale(64),
                child: OverflowBox(
                  minWidth:
                      box.maxWidth + AppSpaceTokens.s2 * AppSpaceTokens.s16,
                  maxWidth:
                      box.maxWidth + AppSpaceTokens.s2 * AppSpaceTokens.s16,
                  child: h,
                ),
              ),
            ),
          ],
        ];
        final Widget content = two
            ? Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        ...details,
                        const SizedBox(height: AppSpaceTokens.s24),
                        LiveButtonBox(child: action),
                      ],
                    ),
                  ),
                  const SizedBox(width: AdaptiveMetrics.columnGap),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: more,
                    ),
                  ),
                ],
              )
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  ...details,
                  if (more.isNotEmpty) ...<Widget>[
                    const SizedBox(height: AppSpaceTokens.s24),
                    ...more,
                  ],
                ],
              );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Expanded(
              child: LayoutBuilder(
                builder: (context, list) {
                  final body = Padding(
                    padding: EdgeInsets.fromLTRB(
                      margin,
                      AppSpaceTokens.s16,
                      margin,
                      AppSpaceTokens.s24,
                    ),
                    child: content,
                  );
                  return ListView(
                    padding: EdgeInsets.zero,
                    children: <Widget>[
                      // In the detail pane the cover is a card inside the
                      // pane's margins, its corners rounded, over the
                      // details.
                      if (PaneBack.inPane(context)) ...<Widget>[
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            margin,
                            MediaQuery.paddingOf(context).top +
                                AppSpaceTokens.s16,
                            margin,
                            0,
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(
                              context.appRadii.lg,
                            ),
                            child: SizedBox(
                              height: eventCoverHeight(context),
                              child: cover,
                            ),
                          ),
                        ),
                        body,
                      ]
                      // On its own page the cover is a band from edge to
                      // edge that takes every row the details leave, so a
                      // tall window has no empty lower half (C84).
                      else
                        MediaFillColumn(
                          media: cover,
                          content: body,
                          viewport: list.maxHeight,
                          minMedia: eventCoverHeight(context),
                        ),
                    ],
                  );
                },
              ),
            ),
            if (!two)
              SafeArea(
                top: false,
                minimum: const EdgeInsets.only(bottom: AppSpaceTokens.s24),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    margin,
                    AppSpaceTokens.s8,
                    margin,
                    0,
                  ),
                  child: LiveButtonBox(
                    alignment: Alignment.center,
                    child: action,
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// Whether the event page offers the guest list to the viewer: a ticket
/// holder (never the host, who has See Attendees) of an event that shows it.
bool showsGuestListRow(Event event) =>
    !event.isHost &&
    event.canSeeGuestList &&
    event.status != EventStatus.cancelled &&
    event.status != EventStatus.draft;

/// The Guest List row: a people glyph, the label, how many are going and a
/// chevron.
class _GuestListRow extends StatelessWidget {
  const _GuestListRow({required this.count, required this.onPressed});

  final int count;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.circular(context.appRadii.md),
      semanticLabel: '${l10n.eventGuestListRow}, ${formatCount(count)}',
      builder: (context, state) => Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s12),
        child: Row(
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            Icon(AppIcons.users, size: 24, color: colors.textPrimary),
            Expanded(
              child: Text(
                l10n.eventGuestListRow,
                style: type.bodyStrong.copyWith(color: colors.textPrimary),
              ),
            ),
            Text(
              formatCount(count),
              style: type.body.copyWith(color: colors.textSecondary),
            ),
            Icon(
              AppIcons.chevronRight,
              size: AppIconTokens.sm,
              color: colors.textSecondary,
            ),
          ],
        ),
      ),
    );
  }
}
