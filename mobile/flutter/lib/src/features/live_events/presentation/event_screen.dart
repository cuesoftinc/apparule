import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/event_header.dart';
import 'package:apparule/src/core/ui/person_row.dart';
import 'package:apparule/src/core/ui/rsvp_control.dart' hide Rsvp;
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/event_calendar.dart';
import 'package:apparule/src/features/live_events/presentation/live_format.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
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
        () => unawaited(const RunwaysRoute().push<void>(context)),
      ),
      EventStatus.cancelled => (
        l10n.eventFindOthers,
        ButtonKind.secondary,
        () => unawaited(const EventsRoute().push<void>(context)),
      ),
      EventStatus.upcoming => (
        l10n.eventAddToCalendar,
        ButtonKind.primary,
        _busy ? null : () => unawaited(_addToCalendar(event)),
      ),
    };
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
                onMore: event.isHost ? null : () => unawaited(_report(event)),
                moreLabel: l10n.reportMoreLabel,
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s16,
                  0,
                ),
                child: status == EventStatus.upcoming && !event.isHost
                    ? Align(
                        alignment: Alignment.centerLeft,
                        child: RsvpControl(
                          value: rsvpToControl(rsvp),
                          onChanged: (v) =>
                              unawaited(_answer(event, rsvpFromControl(v))),
                        ),
                      )
                    : banner,
              ),
              if (event.isHost && status == EventStatus.upcoming)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpaceTokens.s16,
                    AppSpaceTokens.s12,
                    AppSpaceTokens.s16,
                    0,
                  ),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Button(
                      label: l10n.eventViewAttendees,
                      kind: ButtonKind.tonal,
                      size: ButtonSize.sm,
                      onPressed: () => unawaited(
                        EventAttendeesRoute(id: event.id).push<void>(context),
                      ),
                    ),
                  ),
                ),
              if (event.description.isNotEmpty)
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
                      Text(
                        l10n.eventAbout,
                        style: type.bodyStrong.copyWith(
                          color: colors.textPrimary,
                        ),
                      ),
                      const SizedBox(height: AppSpaceTokens.s12),
                      Text(
                        event.description,
                        style: type.body.copyWith(color: colors.textPrimary),
                      ),
                    ],
                  ),
                ),
              if (event.host.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpaceTokens.s16,
                    AppSpaceTokens.s16,
                    AppSpaceTokens.s16,
                    AppSpaceTokens.s16,
                  ),
                  child: PersonRow(
                    name: event.hostName,
                    meta: l10n.eventHostRole(event.city),
                    image: livePicture(event.hostAvatarAsset),
                    followLabel: l10n.eventFollow,
                    followingLabel: l10n.eventFollowing,
                    following: event.isHost || !event.hostIsDesigner
                        ? null
                        : follows,
                    onPressed: () => unawaited(
                      PublicProfileRoute(
                        username: event.host,
                      ).push<void>(context),
                    ),
                    onFollowTap: () => unawaited(
                      runAction(
                        context,
                        () => ref
                            .read(followGraphControllerProvider.notifier)
                            .setFollow(event.host, follow: !follows),
                      ),
                    ),
                  ),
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
            child: Button(
              label: actionLabel,
              kind: actionKind,
              expand: true,
              onPressed: action,
            ),
          ),
        ),
      ],
    );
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
    await runAction(
      context,
      () => shareEventCalendar(ref.read(eventRepositoryProvider), event),
    );
    if (mounted) setState(() => _busy = false);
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
              child: IconButton(
                tooltip: context.l10n.liveBack,
                onPressed: () => leaveScreen(context),
                icon: const Icon(AppIcons.chevronLeft),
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

class _EventSkeleton extends StatelessWidget {
  const _EventSkeleton();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: <Widget>[
      Expanded(
        child: ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.zero,
          children: <Widget>[
            AspectRatio(
              aspectRatio: 393 / 220,
              child: LayoutBuilder(
                builder: (context, box) => LiveBar(
                  width: box.maxWidth,
                  height: box.maxHeight,
                  radius: 0,
                ),
              ),
            ),
            const Padding(
              padding: EdgeInsets.all(AppSpaceTokens.s16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: AppSpaceTokens.s12,
                children: <Widget>[
                  LiveBar(width: 120, height: 14),
                  LiveBar(width: 80, height: 12),
                  LiveBar(width: 240, height: 14),
                  LiveBar(width: 280, height: 14),
                  LiveBar(width: 180, height: 14),
                ],
              ),
            ),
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
          child: Button(
            label: context.l10n.eventAddToCalendar,
            kind: ButtonKind.secondary,
            expand: true,
            onPressed: null,
          ),
        ),
      ),
    ],
  );
}
