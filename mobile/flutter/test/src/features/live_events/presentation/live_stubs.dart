import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/data/live_repository_fake.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/domain/live_scale.dart';

final DateTime day = DateTime(2999, 12, 5, 19);

LiveStream aStream(
  String id, {
  String title = 'Ankara Fittings Live',
  LiveState state = LiveState.live,
  String? eventId,
  String? manifest,
  DateTime? startsAt,
  Map<String, int> reactions = const <String, int>{},
  int watching = 1200,
  bool commentsEnabled = true,
  String? lookPostId,
  LiveLoad load = LiveLoad.normal,
  LiveAccess access = LiveAccess.free,
}) => LiveStream(
  id: id,
  host: 'zainab',
  hostName: 'Atelier Zainab',
  hostAvatarAsset: '',
  title: title,
  state: state,
  posterAsset: '',
  watching: watching,
  peak: watching,
  eventId: eventId,
  manifestUrl: manifest,
  startsAt: startsAt,
  reactions: reactions,
  hostId: 'acc-zainab',
  commentsEnabled: commentsEnabled,
  lookPostId: lookPostId,
  load: load,
  access: access,
);

Event event(
  String id, {
  EventStatus status = EventStatus.upcoming,
  Rsvp rsvp = Rsvp.notGoing,
  bool isHost = false,
  String city = 'Lagos',
  DateTime? startsAt,
  String? liveId,
  bool hostFollowed = false,
  String? fashionWeekId,
  String country = '',
  bool guestListVisible = false,
  bool canSeeGuestList = false,
  bool online = false,
  LiveAccess? liveAccess,
  String host = 'kola',
  String hostName = 'Kola Studio',
}) => Event(
  id: id,
  title: 'Night Market $id',
  host: host,
  hostName: hostName,
  coverAsset: '',
  startsAt: startsAt ?? day,
  venue: 'Landmark Centre',
  city: city,
  going: 128,
  interested: 342,
  rsvp: rsvp,
  description: 'An evening of Ankara, aso oke and bridal looks.',
  status: status,
  endsAt: (startsAt ?? day).add(const Duration(hours: 3)),
  hostId: 'acc-kola',
  isHost: isHost,
  liveId: liveId,
  hostFollowed: hostFollowed,
  fashionWeekId: fashionWeekId,
  country: country,
  guestListVisible: guestListVisible,
  canSeeGuestList: canSeeGuestList,
  online: online,
  liveAccess: liveAccess,
);

FashionWeek week(String id, {String country = 'Nigeria'}) => FashionWeek(
  id: id,
  name: 'Africa Fashion Week $id',
  city: 'Lagos',
  country: country,
  first: DateTime(2999, 12, 12),
  last: DateTime(2999, 12, 13),
  coverAsset: '',
);

EventAttendee guest(String name, {bool going = true, bool designer = false}) =>
    EventAttendee(
      id: 'acc-$name',
      username: name,
      displayName: 'Name $name',
      avatarAsset: '',
      going: going,
      isDesigner: designer,
    );

/// A live repository the test drives: what it answers, what it was asked.
class StubLive implements LiveRepository {
  List<LiveStream> streams = <LiveStream>[];
  Error? listError;
  LiveStream? one;
  Error? oneError;
  List<LiveComment> comments0 = <LiveComment>[];
  Error? goLiveError;
  LiveIngest? ingestValue = const LiveIngest(
    url: 'rtmp://host:1935/live',
    streamKey: 'abc?key=k',
  );
  int notReadyStarts = 0;
  LiveSummary? summaryValue;
  Error? summaryError;
  final List<String> calls = <String>[];
  String? pinnedLook;
  String? lastEventId;
  bool? commentsAllowed;

  @override
  Future<List<LiveStream>> liveNow() async {
    calls.add('liveNow');
    if (listError != null) throw listError!;
    return streams;
  }

  @override
  Future<PagedPage<LiveStream>> livePage({String? cursor}) async =>
      pageOfList(await liveNow(), cursor);

  @override
  Future<LiveStream> stream(String id) async {
    calls.add('stream $id');
    if (oneError != null) throw oneError!;
    return one ?? streams.firstWhere((s) => s.id == id);
  }

  @override
  Future<List<LiveComment>> comments(String id) async => comments0;

  @override
  Future<LiveComment> sendComment(String id, String text) async {
    calls.add('comment $text');
    final c = LiveComment(
      id: 'sent${comments0.length}',
      author: 'viewer',
      avatarAsset: '',
      text: text,
      at: day,
    );
    comments0 = <LiveComment>[...comments0, c];
    return c;
  }

  @override
  Future<LiveStream> goLive({
    required String title,
    String? eventId,
    String? lookPostId,
    bool allowComments = true,
  }) async {
    calls.add('goLive $title');
    lastEventId = eventId;
    pinnedLook = lookPostId;
    commentsAllowed = allowComments;
    if (goLiveError != null) throw goLiveError!;
    return aStream('new', state: LiveState.upcoming);
  }

  @override
  Future<LiveIngest?> ingest(String id) async {
    calls.add('ingest $id');
    return ingestValue;
  }

  @override
  Future<LiveStream> start(String id) async {
    calls.add('start $id');
    if (notReadyStarts > 0) {
      notReadyStarts--;
      throw ApiFailure('not ready', status: 409, code: 'stream_not_ready');
    }
    return aStream(id);
  }

  @override
  Future<LiveStream> end(String id) async {
    calls.add('end $id');
    return aStream(id, state: LiveState.ended);
  }

  @override
  Future<LiveSummary> summary(String id) async {
    calls.add('summary $id');
    if (summaryError != null) throw summaryError!;
    return summaryValue ??
        const LiveSummary(
          durationSeconds: 2538,
          peak: 1400,
          unique: 2400,
          comments: 318,
          hearts: 4100,
          newFollowers: 86,
        );
  }

  @override
  Future<void> react(String id, String kind, {int count = 1}) async {
    calls.add('react $kind $count');
  }

  @override
  Future<void> publishReplay(String id) async {
    calls.add('replay $id');
  }

  @override
  Future<void> setReplayHidden(String postId, {required bool hidden}) async {
    calls.add('hidden $postId $hidden');
  }

  @override
  Future<void> deleteReplay(String postId) async {
    calls.add('delete $postId');
  }
}

/// An event repository the test drives.
class StubEvents implements EventRepository {
  StubEvents({EventRepositoryFake? inner})
    : inner = inner ?? EventRepositoryFake();

  List<Event> list = <Event>[];
  Error? listError;
  Event? one;
  Error? oneError;
  List<FashionWeek> weeks = <FashionWeek>[];
  Error? weeksError;
  List<EventAttendee> going = <EventAttendee>[];
  List<EventAttendee> interested = <EventAttendee>[];
  Error? guestsError;
  Error? createError;
  final List<String> calls = <String>[];
  Map<String, Object?>? created;

  @override
  Future<List<Event>> events({String? fashionWeekId}) async {
    calls.add('events ${fashionWeekId ?? ''}');
    if (listError != null) throw listError!;
    return <Event>[
      for (final e in list)
        if (fashionWeekId == null || e.fashionWeekId == fashionWeekId) e,
    ];
  }

  @override
  Future<PagedPage<Event>> eventsPage({
    String? fashionWeekId,
    String? cursor,
  }) async => pageOfList(await events(fashionWeekId: fashionWeekId), cursor);

  @override
  Future<Event> event(String id) async {
    calls.add('event $id');
    if (oneError != null) throw oneError!;
    return one ?? list.firstWhere((e) => e.id == id);
  }

  @override
  Future<Event> rsvp(String id, Rsvp value) async {
    calls.add('rsvp $id ${value.name}');
    final e = await event(id);
    return e.copyWith(rsvp: value);
  }

  @override
  Future<Event> create({
    required String title,
    required DateTime startsAt,
    required String venue,
    required String city,
    DateTime? endsAt,
    String description = '',
    String? fashionWeekId,
    String timezone = 'UTC',
    String country = '',
    bool guestListVisible = false,
    bool online = false,
    String? coverMediaId,
    bool publish = true,
  }) async {
    calls.add('create $title');
    if (createError != null) throw createError!;
    created = <String, Object?>{
      'title': title,
      'startsAt': startsAt,
      'venue': venue,
      'city': city,
      'week': fashionWeekId,
      'country': country,
      'guestList': guestListVisible,
      'online': online,
      'cover': coverMediaId,
      'publish': publish,
    };
    return event('made');
  }

  /// What the tickets, invites and host calls answer: the in-memory fake.
  final EventRepositoryFake inner;
  List<Event> mine = <Event>[];
  Error? mineError;

  @override
  Future<List<Event>> myEvents() async {
    calls.add('myEvents');
    if (mineError != null) throw mineError!;
    return mine;
  }

  @override
  Future<PagedPage<Event>> myEventsPage({String? cursor}) async =>
      pageOfList(await myEvents(), cursor);

  @override
  Future<Event> update(
    String id, {
    required String title,
    required DateTime startsAt,
    required String venue,
    required String city,
    DateTime? endsAt,
    String description = '',
    String? fashionWeekId,
    String timezone = 'UTC',
    String country = '',
    bool guestListVisible = false,
    bool online = false,
    String? coverMediaId,
  }) async {
    calls.add('update $id $title');
    created = <String, Object?>{
      'title': title,
      'venue': venue,
      'city': city,
      'country': country,
      'guestList': guestListVisible,
    };
    return event(id);
  }

  @override
  Future<Event> publish(String id) async {
    calls.add('publish $id');
    return (await event(id)).copyWith(status: EventStatus.upcoming);
  }

  @override
  Future<Event> cancel(String id) async {
    calls.add('cancel $id');
    return (await event(id)).copyWith(status: EventStatus.cancelled);
  }

  @override
  Future<void> deleteDraft(String id) async => calls.add('delete $id');

  @override
  Future<List<TicketTier>> ticketTiers(String eventId) =>
      inner.ticketTiers(eventId);

  @override
  Future<TicketTier> createTier(
    String eventId, {
    required String name,
    required int priceMinor,
    required String currency,
    required int quantity,
  }) {
    calls.add('createTier $name');
    return inner.createTier(
      eventId,
      name: name,
      priceMinor: priceMinor,
      currency: currency,
      quantity: quantity,
    );
  }

  @override
  Future<TicketTier> updateTier(
    String tierId, {
    required String name,
    required int priceMinor,
    required int quantity,
  }) => inner.updateTier(
    tierId,
    name: name,
    priceMinor: priceMinor,
    quantity: quantity,
  );

  @override
  Future<void> deleteTier(String tierId) => inner.deleteTier(tierId);

  @override
  Future<TicketSales> sales(String eventId) => inner.sales(eventId);

  @override
  Future<TicketCheckout> checkout(
    String eventId, {
    required String tierId,
    required int quantity,
  }) {
    calls.add('checkout $tierId $quantity');
    return inner.checkout(eventId, tierId: tierId, quantity: quantity);
  }

  @override
  Future<TicketVerification> verifyPayment(
    String orderId, {
    String? reference,
  }) {
    calls.add('verify $orderId');
    return inner.verifyPayment(orderId, reference: reference);
  }

  @override
  Future<PagedPage<MyTicket>> myTicketsPage({String? cursor}) =>
      inner.myTicketsPage(cursor: cursor);

  @override
  Future<EventInvite> inviteDesigner(
    String eventId, {
    required String username,
    String message = '',
  }) {
    calls.add('invite $username');
    return inner.inviteDesigner(eventId, username: username, message: message);
  }

  @override
  Future<PagedPage<EventInvite>> eventInvitesPage(
    String eventId, {
    String? cursor,
  }) => inner.eventInvitesPage(eventId, cursor: cursor);

  @override
  Future<void> withdrawInvite(String inviteId) {
    calls.add('withdraw $inviteId');
    return inner.withdrawInvite(inviteId);
  }

  @override
  Future<PagedPage<EventInvite>> myInvitesPage({
    InviteState? state,
    String? cursor,
  }) => inner.myInvitesPage(state: state, cursor: cursor);

  @override
  Future<EventInvite> acceptInvite(String inviteId) {
    calls.add('accept $inviteId');
    return inner.acceptInvite(inviteId);
  }

  @override
  Future<EventInvite> declineInvite(String inviteId) {
    calls.add('decline $inviteId');
    return inner.declineInvite(inviteId);
  }

  @override
  Future<String> uploadCover(
    String source, {
    void Function(double fraction)? onProgress,
    void Function()? onSafetyCheckStarting,
  }) async {
    calls.add('cover $source');
    return 'cover-$source';
  }

  @override
  Future<List<String>> attendees(String id) async => <String>[
    for (final g in going) g.username,
  ];

  @override
  Future<PagedPage<EventAttendee>> guestsPage(
    String id, {
    required bool going,
    String? cursor,
  }) async {
    calls.add('guests $id $going');
    if (guestsError != null) throw guestsError!;
    return pageOfList(going ? this.going : interested, cursor);
  }

  @override
  Future<String> calendar(String id) async {
    calls.add('calendar $id');
    return 'BEGIN:VCALENDAR\r\nEND:VCALENDAR\r\n';
  }

  @override
  Future<List<FashionWeek>> fashionWeeks() async {
    calls.add('weeks');
    if (weeksError != null) throw weeksError!;
    return weeks;
  }

  @override
  Future<PagedPage<FashionWeek>> fashionWeeksPage({String? cursor}) async =>
      pageOfList(await fashionWeeks(), cursor);

  @override
  Future<FashionWeek> fashionWeek(String id) async {
    final all = await fashionWeeks();
    return all.firstWhere(
      (w) => w.id == id,
      orElse: () => throw NotFoundError('no week'),
    );
  }
}

NoAccessError denied([String? reason]) => NoAccessError('no', reason: reason);
