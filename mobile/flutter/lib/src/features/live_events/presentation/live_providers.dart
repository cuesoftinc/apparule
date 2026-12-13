import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/profile/data/roles_repository.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The streams a screen lists: where the deployment runs no live, only the
/// replays (no Live Now, no Upcoming that could never start).
List<LiveStream> shownStreams(List<LiveStream> all, {required bool live}) =>
    live
    ? all
    : <LiveStream>[
        for (final s in all)
          if (s.state != LiveState.live && s.state != LiveState.upcoming) s,
      ];

/// The streams of one state in this list.
extension LiveStreamsOf on Iterable<LiveStream> {
  List<LiveStream> of(LiveState state) => <LiveStream>[
    for (final s in this)
      if (s.state == state) s,
  ];
}

/// What the Runways page lists: pages of streams (live, upcoming, then the
/// replays page by page).
class RunwaysNotifier extends PagedNotifier<LiveStream> {
  @override
  Future<PagedState<LiveStream>> build() {
    ref.watch(capabilityShownProvider(Capability.live));
    return super.build();
  }

  @override
  Future<PagedPage<LiveStream>> fetchPage(String? cursor) async {
    final live = ref.read(capabilityShownProvider(Capability.live));
    final page = await ref
        .read(liveRepositoryProvider)
        .livePage(cursor: cursor);
    return PagedPage<LiveStream>(
      shownStreams(page.items, live: live),
      page.nextCursor,
    );
  }

  @override
  Object keyOf(LiveStream item) => item.id;
}

final AsyncNotifierProvider<RunwaysNotifier, PagedState<LiveStream>>
runwaysProvider =
    AsyncNotifierProvider.autoDispose<RunwaysNotifier, PagedState<LiveStream>>(
      RunwaysNotifier.new,
    );

/// The fashion weeks the Runways page shows under its streams.
final FutureProvider<List<FashionWeek>> runwayWeeksProvider =
    FutureProvider.autoDispose<List<FashionWeek>>(
      (ref) async =>
          (await ref.watch(eventRepositoryProvider).fashionWeeksPage()).items,
    );

/// One fashion week with its events and the streams that belong to them.
class FashionWeekDetail {
  const FashionWeekDetail({
    required this.week,
    required this.events,
    required this.runways,
  });

  final FashionWeek week;
  final List<Event> events;
  final List<LiveStream> runways;

  /// The week's cover, or the first event's when the week has none.
  String get cover {
    if (week.coverAsset.isNotEmpty) return week.coverAsset;
    for (final e in events) {
      if (e.coverAsset.isNotEmpty) return e.coverAsset;
    }
    return '';
  }
}

// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final fashionWeekDetailProvider = FutureProvider.autoDispose
    .family<FashionWeekDetail, String>((ref, id) async {
      final liveOn = ref.watch(capabilityShownProvider(Capability.live));
      final events = ref.watch(eventRepositoryProvider);
      final live = ref.watch(liveRepositoryProvider);
      final week = await events.fashionWeek(id);
      final inWeek = await events.events(fashionWeekId: id);
      final ids = <String>{for (final e in inWeek) e.id};
      final streams = shownStreams(await live.liveNow(), live: liveOn);
      return FashionWeekDetail(
        week: week,
        events: inWeek,
        runways: <LiveStream>[
          for (final s in streams)
            if (s.eventId != null && ids.contains(s.eventId)) s,
        ],
      );
    });

/// The events list: pages of events, soonest first.
class EventsListNotifier extends PagedNotifier<Event> {
  @override
  Future<PagedPage<Event>> fetchPage(String? cursor) =>
      ref.read(eventRepositoryProvider).eventsPage(cursor: cursor);

  @override
  Object keyOf(Event item) => item.id;
}

final AsyncNotifierProvider<EventsListNotifier, PagedState<Event>>
eventsListProvider =
    AsyncNotifierProvider.autoDispose<EventsListNotifier, PagedState<Event>>(
      EventsListNotifier.new,
    );

/// The events of one fashion week, in pages.
class WeekEventsNotifier extends PagedNotifier<Event> {
  WeekEventsNotifier(this.weekId);

  final String weekId;

  @override
  Future<PagedPage<Event>> fetchPage(String? cursor) => ref
      .read(eventRepositoryProvider)
      .eventsPage(fashionWeekId: weekId, cursor: cursor);

  @override
  Object keyOf(Event item) => item.id;
}

// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final weekEventsProvider = AsyncNotifierProvider.autoDispose
    .family<WeekEventsNotifier, PagedState<Event>, String>(
      WeekEventsNotifier.new,
    );

// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final eventDetailProvider = FutureProvider.autoDispose.family<Event, String>(
  (ref, id) => ref.watch(eventRepositoryProvider).event(id),
);

/// The key of one guest list: an event and which side of it.
typedef GuestListKey = ({String id, bool going});

/// One side of an event's guest list, in pages.
class GuestListNotifier extends PagedNotifier<EventAttendee> {
  GuestListNotifier(this.key);

  final GuestListKey key;

  @override
  Future<PagedPage<EventAttendee>> fetchPage(String? cursor) => ref
      .read(eventRepositoryProvider)
      .guestsPage(key.id, going: key.going, cursor: cursor);

  @override
  Object keyOf(EventAttendee item) => item.id;
}

// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final guestListProvider = AsyncNotifierProvider.autoDispose
    .family<GuestListNotifier, PagedState<EventAttendee>, GuestListKey>(
      GuestListNotifier.new,
    );

/// The viewer's own events: drafts, published, cancelled and past, in pages.
class MyEventsNotifier extends PagedNotifier<Event> {
  @override
  Future<PagedPage<Event>> fetchPage(String? cursor) =>
      ref.read(eventRepositoryProvider).myEventsPage(cursor: cursor);

  @override
  Object keyOf(Event item) => item.id;
}

final AsyncNotifierProvider<MyEventsNotifier, PagedState<Event>>
myEventsProvider =
    AsyncNotifierProvider.autoDispose<MyEventsNotifier, PagedState<Event>>(
      MyEventsNotifier.new,
    );

/// Every event the viewer hosts, for the pickers that need the whole set (a
/// show's ticketed event, a booking's event); not a timeline.
final FutureProvider<List<Event>> hostedEventsProvider =
    FutureProvider.autoDispose<List<Event>>(
      (ref) => ref.watch(eventRepositoryProvider).myEvents(),
    );

// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final ticketTiersProvider = FutureProvider.autoDispose
    .family<List<TicketTier>, String>(
      (ref, id) => ref.watch(eventRepositoryProvider).ticketTiers(id),
    );

// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final ticketSalesProvider = FutureProvider.autoDispose
    .family<TicketSales, String>(
      (ref, id) => ref.watch(eventRepositoryProvider).sales(id),
    );

/// The viewer's tickets, newest first, in pages.
class MyTicketsNotifier extends PagedNotifier<MyTicket> {
  @override
  Future<PagedPage<MyTicket>> fetchPage(String? cursor) =>
      ref.read(eventRepositoryProvider).myTicketsPage(cursor: cursor);

  @override
  Object keyOf(MyTicket item) => item.ticket.id;
}

final AsyncNotifierProvider<MyTicketsNotifier, PagedState<MyTicket>>
myTicketsProvider =
    AsyncNotifierProvider.autoDispose<MyTicketsNotifier, PagedState<MyTicket>>(
      MyTicketsNotifier.new,
    );

/// The invites a host sent for one event, in pages.
class EventInvitesNotifier extends PagedNotifier<EventInvite> {
  EventInvitesNotifier(this.eventId);

  final String eventId;

  @override
  Future<PagedPage<EventInvite>> fetchPage(String? cursor) => ref
      .read(eventRepositoryProvider)
      .eventInvitesPage(eventId, cursor: cursor);

  @override
  Object keyOf(EventInvite item) => item.id;
}

// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final eventInvitesProvider = AsyncNotifierProvider.autoDispose
    .family<EventInvitesNotifier, PagedState<EventInvite>, String>(
      EventInvitesNotifier.new,
    );

/// The invites sent to the viewer, pending first, in pages.
class MyInvitesNotifier extends PagedNotifier<EventInvite> {
  @override
  Future<PagedPage<EventInvite>> fetchPage(String? cursor) =>
      ref.read(eventRepositoryProvider).myInvitesPage(cursor: cursor);

  @override
  Object keyOf(EventInvite item) => item.id;
}

final AsyncNotifierProvider<MyInvitesNotifier, PagedState<EventInvite>>
myInvitesProvider =
    AsyncNotifierProvider.autoDispose<
      MyInvitesNotifier,
      PagedState<EventInvite>
    >(
      MyInvitesNotifier.new,
    );

/// What the signed-in account may host: events (designers, staff and
/// organisers) and lives (designers and organisers aged 18 and over).
class HostAccess {
  const HostAccess({
    required this.events,
    required this.live,
    required this.venue,
    required this.adult,
    required this.organiser,
  });

  final bool events;
  final bool live;

  /// An event may name a venue; otherwise it is online.
  final bool venue;
  final bool adult;
  final bool organiser;
}

/// [HostAccess] of the signed-in account, null while it is read. A roles
/// read that fails counts as no organiser role.
final Provider<HostAccess?> hostAccessProvider =
    Provider.autoDispose<HostAccess?>((ref) {
      final viewer = ref.watch(signedInViewerProvider).value;
      if (viewer == null) return null;
      final organiser =
          (ref.watch(myRolesProvider).value ?? const <String>{}).contains(
            organiserRole,
          ) &&
          viewer.isAdult;
      return HostAccess(
        events: viewer.canHostEvents || organiser,
        live: viewer.canHostLive || organiser,
        venue: viewer.canSetEventVenue || organiser,
        adult: viewer.isAdult,
        organiser: organiser,
      );
    });

/// The socket frames that make a live room reread: its state, its chat, and
/// the room listening (anything published before that was missed).
const liveRoomPings = {'live.state', 'live.comments', 'subscribed'};

/// How often a live room is read while the realtime socket is down.
final liveRoomPollProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 3),
);

/// The host's own looks a live can pin.
final FutureProvider<List<Post>> ownLooksProvider =
    FutureProvider.autoDispose<List<Post>>((ref) async {
      final viewer = await ref.watch(signedInViewerProvider.future);
      final posts = await ref
          .watch(postRepositoryProvider)
          .postsBy(viewer.username);
      return <Post>[
        for (final p in posts)
          if (p.media.isNotEmpty) p,
      ];
    });

/// One look by post id, for the pinned look chip of a live.
// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final lookProvider = FutureProvider.autoDispose.family<Post, String>(
  (ref, id) => ref.watch(postRepositoryProvider).post(id),
);

/// `Ankara Suit · £85`: the look's first caption line and its price.
String lookLabel(Post look) {
  final first = look.caption.split('\n').first.trim();
  final name = first.length > 28 ? '${first.substring(0, 27)}…' : first;
  final price = look.basePriceCents;
  if (price == null) return name;
  return '$name · ${formatMoney(price, currency: look.currency)}';
}
