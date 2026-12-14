import 'dart:async' show unawaited;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_children_view.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/chip_row.dart';
import 'package:apparule/src/core/ui/person_row.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/search_field.dart';
import 'package:apparule/src/core/ui/share_origin.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/text_field.dart' show kFieldMinHeight;
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/event_calendar.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Event Attendees (Figma 419:10848): the host's guest list, Going and
/// Interested chips with their counts, a search field and a row per person
/// with Follow for designers.
class EventAttendeesScreen extends ConsumerStatefulWidget {
  const EventAttendeesScreen({required this.id, super.key});

  final String id;

  @override
  ConsumerState<EventAttendeesScreen> createState() =>
      _EventAttendeesScreenState();
}

class _EventAttendeesScreenState extends ConsumerState<EventAttendeesScreen> {
  /// The search field beside the chips on the iPad.
  static const double searchWidth = 360;

  bool _going = true;
  String _query = '';
  final TextEditingController _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final going = ref.watch(guestListProvider((id: widget.id, going: true)));
    final interested = ref.watch(
      guestListProvider((id: widget.id, going: false)),
    );
    final active = _going ? going : interested;
    final event = ref.watch(eventDetailProvider(widget.id)).value;
    final guestView = event != null && !event.isHost;
    String count(AsyncValue<PagedState<EventAttendee>> list, int? known) {
      if (known != null) return formatCount(known);
      final loaded = list.value;
      return loaded == null || loaded.hasMore
          ? ''
          : formatCount(loaded.items.length);
    }

    return LivePage(
      title: l10n.attendeesTitle,
      body: switch (active) {
        AsyncValue(:final value?) => _list(
          context,
          value,
          guestView,
          count(going, event?.going),
          count(interested, event?.interested),
        ),
        AsyncError() => LiveLoadFailed(
          title: l10n.attendeesErrorTitle,
          onRetry: () => ref
            ..invalidate(guestListProvider((id: widget.id, going: true)))
            ..invalidate(guestListProvider((id: widget.id, going: false))),
        ),
        _ => const _AttendeesSkeleton(),
      },
    );
  }

  Widget _list(
    BuildContext context,
    PagedState<EventAttendee> page,
    bool guestView,
    String goingCount,
    String interestedCount,
  ) {
    final l10n = context.l10n;
    final overlay = ref.watch(followGraphControllerProvider);
    final guests = page.items;
    final notifier = ref.read(
      guestListProvider((id: widget.id, going: _going)).notifier,
    );
    final shown = <EventAttendee>[
      for (final g in guests)
        if (_query.isEmpty ||
            g.displayName.toLowerCase().contains(_query.toLowerCase()) ||
            g.username.toLowerCase().contains(_query.toLowerCase()))
          g,
    ];
    final chips = ChipRow.filter(
      labels: <String>[
        l10n.attendeesGoing(goingCount).trim(),
        l10n.attendeesInterested(interestedCount).trim(),
      ],
      selected: <int>{if (_going) 0 else 1},
      onToggle: (i) => setState(() => _going = i == 0),
    );
    if (guests.isEmpty && !page.hasMore) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          chips,
          Expanded(
            child: LiveStateView.empty(
              icon: AppIcons.users,
              title: _going
                  ? l10n.attendeesEmptyTitle
                  : l10n.attendeesEmptyInterestedTitle,
              body: l10n.attendeesEmptyBody,
              actionLabel: guestView ? null : l10n.attendeesEmptyAction,
              onAction: guestView ? null : () => unawaited(_share()),
            ),
          ),
        ],
      );
    }
    final search = SearchField(
      controller: _search,
      hint: l10n.attendeesSearch,
      onChanged: (q) => setState(() => _query = q),
    );
    Widget person(EventAttendee g) => PersonRow(
      name: g.displayName,
      meta: <String>[
        if (g.city.isNotEmpty) g.city,
        if (g.isDesigner) l10n.attendeesDesigner else l10n.attendeesShopper,
      ].join(' · '),
      image: livePicture(g.avatarAsset, width: ImageWidth.avatar),
      followLabel: l10n.eventFollow,
      followingLabel: l10n.eventFollowing,
      following: g.isDesigner && !guestView
          ? (overlay[g.username] ?? g.following)
          : null,
      onPressed: () => unawaited(
        PublicProfileRoute(username: g.username).push<void>(context),
      ),
      onFollowTap: () => unawaited(
        runAction(
          context,
          () => ref
              .read(followGraphControllerProvider.notifier)
              .setFollow(
                g.username,
                follow: !(overlay[g.username] ?? g.following),
              ),
        ),
      ),
    );
    return PagedChildrenView<EventAttendee>(
      state: page,
      notifier: notifier,
      skeleton: const _AttendeeRowsSkeleton(rows: 1),
      children: <Widget>[
        if (LiveLayout.wide(context)) ...<Widget>[
          // The chips and the search share one bar across the page.
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpaceTokens.s16),
            child: Row(
              children: <Widget>[
                Expanded(child: chips),
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    end: AppSpaceTokens.s16,
                  ),
                  child: SizedBox(width: searchWidth, child: search),
                ),
              ],
            ),
          ),
          LayoutBuilder(
            builder: (context, box) => LiveGrid(
              columns: LiveLayout.columns(
                box.maxWidth,
                min: LiveLayout.minRow,
                gap: 0,
                least: 2,
                most: 4,
              ),
              gap: 0,
              children: <Widget>[for (final g in shown) person(g)],
            ),
          ),
        ] else ...<Widget>[
          chips,
          Padding(
            padding: const EdgeInsets.all(AppSpaceTokens.s16),
            child: search,
          ),
          for (final g in shown) person(g),
        ],
      ],
    );
  }

  Future<void> _share() async {
    final event = await ref.read(eventDetailProvider(widget.id).future);
    if (!mounted) return;
    final origin = shareOrigin(context);
    await runAction(
      context,
      () => shareEventCalendar(
        ref.read(eventRepositoryProvider),
        event,
        origin: origin,
      ),
    );
  }
}

/// The attendees page while it loads, in the loaded page's layout: the chips
/// and the search (side by side on the iPad), then the rows of people.
class _AttendeesSkeleton extends StatelessWidget {
  const _AttendeesSkeleton();

  @override
  Widget build(BuildContext context) {
    final wide = LiveLayout.wide(context);
    final search = Skeleton.block(
      width: double.infinity,
      height: kFieldMinHeight,
      radius: context.appRadii.md,
    );
    final chips = LiveChipsSkeleton(
      widths: const <double>[96, 116],
      end: wide ? 0 : AppLayoutTokens.pageMargin,
    );
    return ListView(
      physics: const NeverScrollableScrollPhysics(),
      padding: appScrollPadding(
        context,
        const EdgeInsets.only(bottom: AppSpaceTokens.s24),
      ),
      children: <Widget>[
        if (wide) ...<Widget>[
          Padding(
            padding: const EdgeInsets.only(bottom: AppSpaceTokens.s16),
            child: Row(
              children: <Widget>[
                Expanded(child: chips),
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    end: AppSpaceTokens.s16,
                  ),
                  child: SizedBox(
                    width: _EventAttendeesScreenState.searchWidth,
                    child: search,
                  ),
                ),
              ],
            ),
          ),
          const _AttendeeRowsSkeleton(rows: 8),
        ] else ...<Widget>[
          chips,
          Padding(
            padding: const EdgeInsets.all(AppSpaceTokens.s16),
            child: search,
          ),
          const _AttendeeRowsSkeleton(rows: 8),
        ],
      ],
    );
  }
}

/// [rows] rows of people while they load: one column of rows on a phone, the
/// loaded grid's columns on the iPad.
class _AttendeeRowsSkeleton extends StatelessWidget {
  const _AttendeeRowsSkeleton({required this.rows});

  final int rows;

  @override
  Widget build(BuildContext context) {
    if (!LiveLayout.wide(context)) {
      return ExcludeSemantics(
        child: Column(
          children: <Widget>[
            for (var i = 0; i < rows; i++)
              const SkeletonRow(kind: SkeletonRowKind.person),
          ],
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final columns = LiveLayout.columns(
          box.maxWidth,
          min: LiveLayout.minRow,
          gap: 0,
          least: 2,
          most: 4,
        );
        return ExcludeSemantics(
          child: LiveGrid(
            columns: columns,
            gap: 0,
            children: <Widget>[
              for (var i = 0; i < columns * (rows ~/ 2).clamp(1, 8); i++)
                const SkeletonRow(kind: SkeletonRowKind.person),
            ],
          ),
        );
      },
    );
  }
}
