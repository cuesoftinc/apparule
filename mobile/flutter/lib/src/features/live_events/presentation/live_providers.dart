import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Who is reading the live and event screens: the account name and whether it
/// can host (a designer account).
class LiveViewer {
  const LiveViewer({required this.username, required this.isDesigner});

  final String username;
  final bool isDesigner;
}

final FutureProvider<LiveViewer> liveViewerProvider =
    FutureProvider.autoDispose<LiveViewer>((ref) async {
      final me = await ref.watch(profileRepositoryProvider).me();
      final status = await ref.watch(earningsRepositoryProvider).status();
      return LiveViewer(
        username: me?.username ?? '',
        isDesigner: status.enabled,
      );
    });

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

/// How often a live room is read until the realtime service exists.
final liveRoomPollProvider = Provider<Duration>(
  (ref) => const Duration(seconds: 3),
);

/// The host's own looks a live can pin.
final FutureProvider<List<Post>> ownLooksProvider =
    FutureProvider.autoDispose<List<Post>>((ref) async {
      final viewer = await ref.watch(liveViewerProvider.future);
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
