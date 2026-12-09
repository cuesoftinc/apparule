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

/// What the Runways page lists: every stream and the fashion weeks.
class RunwaysData {
  const RunwaysData({required this.streams, required this.weeks});

  final List<LiveStream> streams;
  final List<FashionWeek> weeks;

  List<LiveStream> of(LiveState state) => <LiveStream>[
    for (final s in streams)
      if (s.state == state) s,
  ];

  bool get isEmpty => streams.isEmpty;
}

final FutureProvider<RunwaysData> runwaysProvider =
    FutureProvider.autoDispose<RunwaysData>((ref) async {
      final liveOn = ref.watch(capabilityShownProvider(Capability.live));
      final live = ref.watch(liveRepositoryProvider);
      final events = ref.watch(eventRepositoryProvider);
      final streams = shownStreams(await live.liveNow(), live: liveOn);
      final weeks = await events.fashionWeeks();
      return RunwaysData(streams: streams, weeks: weeks);
    });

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

final FutureProvider<List<Event>> eventsListProvider =
    FutureProvider.autoDispose<List<Event>>(
      (ref) => ref.watch(eventRepositoryProvider).events(),
    );

// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final eventDetailProvider = FutureProvider.autoDispose.family<Event, String>(
  (ref, id) => ref.watch(eventRepositoryProvider).event(id),
);

/// The key of one guest list: an event and which side of it.
typedef GuestListKey = ({String id, bool going});

// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final guestListProvider = FutureProvider.autoDispose
    .family<List<EventAttendee>, GuestListKey>(
      (ref, key) =>
          ref.watch(eventRepositoryProvider).guests(key.id, going: key.going),
    );

/// The viewer's own events: drafts, published, cancelled and past.
final FutureProvider<List<Event>> myEventsProvider =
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

final FutureProvider<List<MyTicket>> myTicketsProvider =
    FutureProvider.autoDispose<List<MyTicket>>(
      (ref) => ref.watch(eventRepositoryProvider).myTickets(),
    );

// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final eventInvitesProvider = FutureProvider.autoDispose
    .family<List<EventInvite>, String>(
      (ref, id) => ref.watch(eventRepositoryProvider).eventInvites(id),
    );

final FutureProvider<List<EventInvite>> myInvitesProvider =
    FutureProvider.autoDispose<List<EventInvite>>(
      (ref) => ref.watch(eventRepositoryProvider).myInvites(),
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
    Provider.autoDispose<HostAccess?>(
      (ref) {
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
      },
    );

/// How often a live room is read until the realtime service exists.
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
