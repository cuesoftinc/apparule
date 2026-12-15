import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/sample/sample_world.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';

LiveState _state(String value) => switch (value) {
  'live' => LiveState.live,
  'upcoming' => LiveState.upcoming,
  _ => LiveState.replay,
};

/// The TEST_MODE live fake over the sample world.
class LiveRepositoryFake implements LiveRepository {
  LiveRepositoryFake({this.viewer = 'maisonadaora', this.states = false}) {
    for (final s in sampleLiveStreams) {
      final host = sampleOf(s.host);
      _streams.add(
        LiveStream(
          id: s.id,
          host: s.host,
          hostName: host.displayName,
          hostAvatarAsset: host.avatarAsset,
          title: s.title,
          state: _state(s.state),
          posterAsset: sampleLookAsset(s.still),
          watching: s.watching,
          peak: s.peak,
          startsAt: s.startsAt,
          lookPostId: s.lookPostId,
          eventId: s.eventId,
        ),
      );
    }
  }

  final String viewer;

  /// Phone pictures of Discover's Loading and Error states: the first
  /// [liveNow] read fails and the second waits before answering.
  final bool states;
  static const Duration _stateWait = Duration(seconds: 40);
  int _liveCalls = 0;
  final List<LiveStream> _streams = <LiveStream>[];
  final Map<String, List<LiveComment>> _comments =
      <String, List<LiveComment>>{};
  final Map<String, int> _hearts = <String, int>{};

  @override
  Future<List<LiveStream>> liveNow() async {
    if (states) {
      final call = _liveCalls++;
      if (call == 0) throw StateError('Live unavailable');
      if (call == 1) await Future<void>.delayed(_stateWait);
    }
    return List<LiveStream>.of(_streams)
      ..sort((a, b) => a.state.index.compareTo(b.state.index));
  }

  @override
  Future<PagedPage<LiveStream>> livePage({String? cursor}) async =>
      pageOfList(await liveNow(), cursor);

  @override
  Future<LiveStream> stream(String id) async =>
      _streams.firstWhere((s) => s.id == id);

  @override
  Future<List<LiveComment>> comments(String id) async {
    final stream = _streams.firstWhere((s) => s.id == id);
    return _comments.putIfAbsent(id, () {
      const lines = <(String, String)>[
        ('chinedu.ok', 'That Ankara suit is beautiful, how long to make it?'),
        ('host', 'Five days, cut to your measurements.'),
        ('obi.nnamdi', 'Is it priced in pounds too?'),
      ];
      return <LiveComment>[
        for (var i = 0; i < lines.length; i++)
          LiveComment(
            id: '$id-c$i',
            author: lines[i].$1 == 'host' ? stream.host : lines[i].$1,
            avatarAsset: sampleAvatarAsset(
              lines[i].$1 == 'host' ? stream.host : lines[i].$1,
            ),
            text: lines[i].$2,
            at: sampleAgo(Duration(minutes: 3 - i)),
            isHost: lines[i].$1 == 'host',
          ),
      ];
    });
  }

  @override
  Future<LiveComment> sendComment(String id, String text) async {
    final list = await comments(id);
    final comment = LiveComment(
      id: '$id-c${list.length}',
      author: viewer,
      avatarAsset: sampleAvatarAsset(viewer),
      text: text,
      at: sampleNow,
    );
    _comments[id] = <LiveComment>[...list, comment];
    return comment;
  }

  @override
  Future<LiveStream> goLive({
    required String title,
    String? lookPostId,
    String? eventId,
    bool allowComments = true,
  }) async {
    final host = sampleOf(viewer);
    final stream = LiveStream(
      id: 'live-own-${_streams.length + 1}',
      host: viewer,
      hostName: host.displayName,
      hostAvatarAsset: host.avatarAsset,
      title: title,
      state: LiveState.live,
      posterAsset: sampleLookAsset('adaora-ivory-mermaid'),
      watching: 1,
      peak: 1,
      lookPostId: lookPostId,
      eventId: eventId,
      commentsEnabled: allowComments,
    );
    _streams.add(stream);
    return stream;
  }

  @override
  Future<LiveIngest?> ingest(String id) async => const LiveIngest(
    url: 'rtmp://localhost:1935/live',
    streamKey: 'fake-key',
  );

  @override
  Future<LiveStream> start(String id) async => stream(id);

  @override
  Future<LiveSummary> summary(String id) async {
    final s = await stream(id);
    return LiveSummary(
      durationSeconds: 2538,
      peak: s.peak,
      unique: s.peak + 1000,
      comments: (_comments[id] ?? const <LiveComment>[]).length,
      hearts: _hearts[id] ?? 0,
      newFollowers: 86,
    );
  }

  @override
  Future<void> react(String id, String kind, {int count = 1}) async {
    _hearts[id] = (_hearts[id] ?? 0) + count;
  }

  @override
  Future<void> publishReplay(String id) async {}

  /// Replays the host hid, by post id.
  final Set<String> hiddenReplays = <String>{};

  @override
  Future<void> setReplayHidden(String postId, {required bool hidden}) async {
    if (hidden) {
      hiddenReplays.add(postId);
    } else {
      hiddenReplays.remove(postId);
    }
  }

  @override
  Future<void> deleteReplay(String postId) async {
    hiddenReplays.remove(postId);
  }

  @override
  Future<LiveStream> end(String id) async {
    final i = _streams.indexWhere((s) => s.id == id);
    final old = _streams[i];
    return _streams[i] = LiveStream(
      id: old.id,
      host: old.host,
      hostName: old.hostName,
      hostAvatarAsset: old.hostAvatarAsset,
      title: old.title,
      state: LiveState.replay,
      posterAsset: old.posterAsset,
      watching: old.peak,
      peak: old.peak,
      lookPostId: old.lookPostId,
      eventId: old.eventId,
    );
  }
}

/// The TEST_MODE event fake over the sample world.
class EventRepositoryFake implements EventRepository {
  EventRepositoryFake({this.viewer = 'temi.adeyemi'}) {
    for (final e in sampleEvents) {
      final host = sampleOf(e.host);
      _events.add(
        Event(
          id: e.id,
          title: e.title,
          host: e.host,
          hostName: host.displayName,
          coverAsset: sampleLookAsset(e.still),
          startsAt: e.startsAt,
          venue: e.venue,
          city: e.city,
          going: e.going,
          fashionWeekId: e.fashionWeekId,
          description:
              'An evening of looks from ${host.displayName}, with a runway '
              'show and live fittings after.',
          interested: e.going * 2,
          endsAt: e.startsAt.add(const Duration(hours: 3)),
          hostId: 'acc-${e.host}',
          hostAvatarAsset: host.avatarAsset,
          isHost: e.host == viewer,
          guestListVisible: true,
        ),
      );
    }
    _seed();
  }

  final String viewer;
  final List<Event> _events = <Event>[];
  final List<TicketTier> _tiers = <TicketTier>[];
  final List<_Order> _orders = <_Order>[];
  final List<EventInvite> _invites = <EventInvite>[];
  final Map<String, String> _inviteEvents = <String, String>{};
  final Map<String, String> _inviteeOf = <String, String>{};
  int _sequence = 0;

  /// What the sample world sells: two tiers on the first event, a free one
  /// on the second, and an invite to the viewer when they are a designer.
  void _seed() {
    const general = SamplePrice.gbp(2500);
    const front = SamplePrice.gbp(6000);
    _tiers.addAll(<TicketTier>[
      TicketTier(
        id: 'tier-bridal-general',
        eventId: 'evt-bridal-runway',
        name: 'General',
        priceMinor: general.minor,
        currency: general.currency,
        quantity: 100,
      ),
      TicketTier(
        id: 'tier-bridal-vip',
        eventId: 'evt-bridal-runway',
        name: 'Front Row',
        priceMinor: front.minor,
        currency: front.currency,
        quantity: 20,
      ),
      TicketTier(
        id: 'tier-afw-free',
        eventId: 'evt-afw-showcase',
        name: 'Free Entry',
        priceMinor: 0,
        currency: general.currency,
        quantity: 200,
      ),
    ]);
    if (sampleOf(viewer).isDesigner && viewer != 'aisha.garba.atelier') {
      _invites.add(
        EventInvite(
          id: 'inv-seed-1',
          state: InviteState.pending,
          message: 'Your looks would open the show beautifully.',
          createdAt: sampleAgo(const Duration(hours: 5)),
          event: _summaryOf('evt-afw-showcase'),
        ),
      );
      _inviteEvents['inv-seed-1'] = 'evt-afw-showcase';
      _inviteeOf['inv-seed-1'] = viewer;
    }
  }

  EventSummary _summaryOf(String eventId) {
    final e = _events.firstWhere((e) => e.id == eventId);
    return EventSummary(
      id: e.id,
      title: e.title,
      startsAt: e.startsAt,
      endsAt: e.endsAt,
      coverAsset: e.coverAsset,
      venue: e.venue,
      city: e.city,
      host: EventPerson(
        id: e.hostId,
        username: e.host,
        displayName: e.hostName,
        avatarAsset: e.hostAvatarAsset,
        isDesigner: e.hostIsDesigner,
      ),
    );
  }

  /// [e] as a reader sees it: what it sells, its line-up and the reader's
  /// own invite.
  Event _read(Event e) {
    final tiers = <TicketTier>[
      for (final t in _tiers)
        if (t.eventId == e.id) t,
    ];
    final cheapest = tiers.isEmpty
        ? null
        : tiers.reduce((a, b) => a.priceMinor <= b.priceMinor ? a : b);
    final accepted = <EventPerson>[
      for (final i in _invites)
        if (_inviteEvents[i.id] == e.id &&
            i.state == InviteState.accepted &&
            i.invitee != null)
          i.invitee!,
    ];
    final mine = <EventInvite>[
      for (final i in _invites)
        if (_inviteEvents[i.id] == e.id && _inviteeOf[i.id] == viewer) i,
    ];
    return e.copyWith(
      canSeeGuestList: e.isHost || (e.guestListVisible && e.rsvp == Rsvp.going),
      ticketing: cheapest == null
          ? null
          : EventTicketing(
              fromMinor: cheapest.priceMinor,
              currency: cheapest.currency,
              soldOut: tiers.every((t) => t.soldOut),
            ),
      clearTicketing: cheapest == null,
      lineup: accepted,
      myInvite: mine.isEmpty
          ? null
          : EventInviteRef(id: mine.last.id, state: mine.last.state),
      clearInvite: mine.isEmpty,
    );
  }

  void _replace(Event event) {
    final i = _events.indexWhere((e) => e.id == event.id);
    _events[i] = event;
  }

  Event _own(String id) {
    final event = _events.firstWhere((e) => e.id == id);
    if (!event.isHost) {
      throw ApiFailure('Not your event', status: 404, code: 'not_found');
    }
    return event;
  }

  @override
  Future<List<Event>> events({String? fashionWeekId}) async => <Event>[
    for (final e in _events)
      if (e.status != EventStatus.draft &&
          e.status != EventStatus.cancelled &&
          (fashionWeekId == null || e.fashionWeekId == fashionWeekId))
        _read(e),
  ]..sort((a, b) => a.startsAt.compareTo(b.startsAt));

  @override
  Future<PagedPage<Event>> eventsPage({
    String? fashionWeekId,
    String? cursor,
  }) async => pageOfList(await events(fashionWeekId: fashionWeekId), cursor);

  @override
  Future<PagedPage<Event>> myEventsPage({String? cursor}) async =>
      pageOfList(await myEvents(), cursor);

  @override
  Future<List<Event>> myEvents() async => <Event>[
    for (final e in _events)
      if (e.isHost) _read(e),
  ]..sort((a, b) => a.startsAt.compareTo(b.startsAt));

  @override
  Future<Event> event(String id) async =>
      _read(_events.firstWhere((e) => e.id == id));

  @override
  Future<Event> rsvp(String id, Rsvp value) async {
    final i = _events.indexWhere((e) => e.id == id);
    final old = _events[i];
    final was = old.rsvp == Rsvp.going;
    final now = value == Rsvp.going;
    return _events[i] = old.copyWith(
      rsvp: value,
      going: old.going + (now ? 1 : 0) - (was ? 1 : 0),
    );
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
    final host = sampleOf(viewer);
    final event = Event(
      status: publish ? EventStatus.upcoming : EventStatus.draft,
      id: 'evt-own-${_events.length + 1}',
      title: title,
      host: viewer,
      hostName: host.displayName,
      // The fake's upload answers the picked photo itself as its id.
      coverAsset: coverMediaId ?? sampleLookAsset('adaora-ivory-mermaid'),
      startsAt: startsAt,
      venue: online ? '' : venue,
      city: online ? '' : city,
      online: online,
      going: 0,
      description: description,
      endsAt: endsAt,
      fashionWeekId: fashionWeekId,
      hostId: 'acc-$viewer',
      hostAvatarAsset: host.avatarAsset,
      isHost: true,
      country: online ? '' : country,
      guestListVisible: guestListVisible,
      canSeeGuestList: true,
    );
    _events.add(event);
    return event;
  }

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
    final old = _own(id);
    if (old.status == EventStatus.cancelled) {
      throw ApiFailure('Cancelled', status: 409, code: 'event_cancelled');
    }
    final next = Event(
      id: old.id,
      title: title,
      host: old.host,
      hostName: old.hostName,
      coverAsset: coverMediaId ?? old.coverAsset,
      startsAt: startsAt,
      venue: online ? '' : venue,
      city: online ? '' : city,
      online: online,
      going: old.going,
      description: description,
      endsAt: endsAt,
      fashionWeekId: fashionWeekId,
      rsvp: old.rsvp,
      interested: old.interested,
      status: old.status,
      hostId: old.hostId,
      hostAvatarAsset: old.hostAvatarAsset,
      isHost: true,
      timezone: timezone,
      country: online ? '' : country,
      guestListVisible: guestListVisible,
      canSeeGuestList: true,
    );
    _replace(next);
    return _read(next);
  }

  @override
  Future<Event> publish(String id) async {
    final old = _own(id);
    if (old.status != EventStatus.draft) {
      throw ApiFailure('Not a draft', status: 409, code: 'event_not_draft');
    }
    final next = old.copyWith(status: EventStatus.upcoming);
    _replace(next);
    return _read(next);
  }

  @override
  Future<Event> cancel(String id) async {
    final old = _own(id);
    if (old.status == EventStatus.cancelled) {
      throw ApiFailure('Cancelled', status: 409, code: 'event_cancelled');
    }
    final next = old.copyWith(status: EventStatus.cancelled);
    _replace(next);
    return _read(next);
  }

  @override
  Future<void> deleteDraft(String id) async {
    final old = _own(id);
    if (old.status != EventStatus.draft) {
      throw ApiFailure('Not a draft', status: 409, code: 'event_not_draft');
    }
    _events.removeWhere((e) => e.id == id);
    _tiers.removeWhere((t) => t.eventId == id);
  }

  @override
  Future<List<TicketTier>> ticketTiers(String eventId) async => <TicketTier>[
    for (final t in _tiers)
      if (t.eventId == eventId) t,
  ]..sort((a, b) => a.priceMinor.compareTo(b.priceMinor));

  @override
  Future<TicketTier> createTier(
    String eventId, {
    required String name,
    required int priceMinor,
    required String currency,
    required int quantity,
  }) async {
    _own(eventId);
    final tier = TicketTier(
      id: 'tier-own-${++_sequence}',
      eventId: eventId,
      name: name,
      priceMinor: priceMinor,
      currency: currency,
      quantity: quantity,
    );
    _tiers.add(tier);
    return tier;
  }

  @override
  Future<TicketTier> updateTier(
    String tierId, {
    required String name,
    required int priceMinor,
    required int quantity,
  }) async {
    final i = _tiers.indexWhere((t) => t.id == tierId);
    final old = _tiers[i];
    _own(old.eventId);
    if (old.hasSales && (priceMinor != old.priceMinor || quantity < old.sold)) {
      throw ApiFailure('Tier has sold', status: 409, code: 'tier_sold');
    }
    return _tiers[i] = TicketTier(
      id: old.id,
      eventId: old.eventId,
      name: name,
      priceMinor: priceMinor,
      currency: old.currency,
      quantity: quantity,
      sold: old.sold,
    );
  }

  @override
  Future<void> deleteTier(String tierId) async {
    final old = _tiers.firstWhere((t) => t.id == tierId);
    _own(old.eventId);
    if (old.hasSales) {
      throw ApiFailure('Tier has sold', status: 409, code: 'tier_sold');
    }
    _tiers.remove(old);
  }

  @override
  Future<TicketSales> sales(String eventId) async {
    _own(eventId);
    final tiers = await ticketTiers(eventId);
    final paid = <_Order>[
      for (final o in _orders)
        if (o.eventId == eventId && o.status == TicketOrderStatus.paid) o,
    ];
    return TicketSales(
      sold: paid.fold(0, (n, o) => n + o.quantity),
      grossMinor: paid.fold(0, (n, o) => n + o.amountMinor),
      currency: tiers.isEmpty ? '' : tiers.first.currency,
      byTier: <TierSales>[
        for (final t in tiers)
          TierSales(
            tierId: t.id,
            name: t.name,
            sold: t.sold,
            grossMinor: t.sold * t.priceMinor,
          ),
      ],
    );
  }

  TicketOrder _orderOf(_Order o) => TicketOrder(
    id: o.id,
    status: o.status,
    quantity: o.quantity,
    amountMinor: o.amountMinor,
    currency: o.currency,
    reference: o.reference,
    tier: _tiers.where((t) => t.id == o.tierId).firstOrNull,
  );

  /// Marks [o] paid and takes its seats; the sold count moves only once.
  void _settle(_Order o) {
    if (o.status == TicketOrderStatus.paid) return;
    o.status = TicketOrderStatus.paid;
    final i = _tiers.indexWhere((t) => t.id == o.tierId);
    final t = _tiers[i];
    _tiers[i] = TicketTier(
      id: t.id,
      eventId: t.eventId,
      name: t.name,
      priceMinor: t.priceMinor,
      currency: t.currency,
      quantity: t.quantity,
      sold: t.sold + o.quantity,
    );
    for (var n = 0; n < o.quantity; n++) {
      o.tickets.add(Ticket(id: 'tkt-${++_sequence}', code: _code(_sequence)));
    }
  }

  static String _code(int n) => 'APP-${(100000 + n * 7919) % 900000 + 100000}';

  @override
  Future<TicketCheckout> checkout(
    String eventId, {
    required String tierId,
    required int quantity,
  }) async {
    final event = _events.firstWhere((e) => e.id == eventId);
    if (event.status != EventStatus.upcoming &&
        event.status != EventStatus.live) {
      throw ApiFailure('Not on sale', status: 409, code: 'event_not_on_sale');
    }
    final tier = _tiers.firstWhere((t) => t.id == tierId);
    if (quantity < 1 || quantity > 6) {
      throw ApiFailure('Quantity', status: 422, code: 'validation_failed');
    }
    if (tier.remaining < quantity) {
      throw ApiFailure('Sold out', status: 409, code: 'sold_out');
    }
    final order = _Order(
      id: 'ord-${++_sequence}',
      eventId: eventId,
      tierId: tierId,
      quantity: quantity,
      amountMinor: tier.priceMinor * quantity,
      currency: tier.currency,
      reference: 'ref-$_sequence',
    );
    _orders.add(order);
    if (tier.isFree) _settle(order);
    return TicketCheckout(
      order: _orderOf(order),
      provider: 'fake',
      tickets: List<Ticket>.of(order.tickets),
    );
  }

  @override
  Future<TicketVerification> verifyPayment(
    String orderId, {
    String? reference,
  }) async {
    final order = _orders.firstWhere((o) => o.id == orderId);
    _settle(order);
    return TicketVerification(
      order: _orderOf(order),
      tickets: List<Ticket>.of(order.tickets),
    );
  }

  @override
  Future<PagedPage<MyTicket>> myTicketsPage({String? cursor}) async =>
      pageOfList(<MyTicket>[
        for (final o in _orders.reversed)
          if (o.status == TicketOrderStatus.paid)
            for (final t in o.tickets)
              MyTicket(
                ticket: t,
                order: _orderOf(o),
                event: _summaryOf(o.eventId),
              ),
      ], cursor);

  @override
  Future<EventInvite> inviteDesigner(
    String eventId, {
    required String username,
    String message = '',
  }) async {
    _own(eventId);
    final person = sampleOf(username);
    if (!person.isDesigner) {
      throw ApiFailure('Designers only', status: 422, code: 'not_designer');
    }
    final duplicate = _invites.any(
      (i) =>
          _inviteEvents[i.id] == eventId &&
          i.invitee?.username == username &&
          i.state == InviteState.pending,
    );
    if (duplicate) {
      throw ApiFailure('Already invited', status: 409, code: 'duplicate');
    }
    final invite = EventInvite(
      id: 'inv-own-${++_sequence}',
      state: InviteState.pending,
      message: message,
      createdAt: sampleNow,
      invitee: EventPerson(
        id: 'acc-$username',
        username: username,
        displayName: person.displayName,
        avatarAsset: person.avatarAsset,
        isDesigner: true,
      ),
    );
    _invites.add(invite);
    _inviteEvents[invite.id] = eventId;
    _inviteeOf[invite.id] = username;
    return invite;
  }

  @override
  Future<PagedPage<EventInvite>> eventInvitesPage(
    String eventId, {
    String? cursor,
  }) async {
    _own(eventId);
    return pageOfList(<EventInvite>[
      for (final i in _invites)
        if (_inviteEvents[i.id] == eventId) i,
    ], cursor);
  }

  void _setInvite(String id, InviteState state) {
    final i = _invites.indexWhere((e) => e.id == id);
    _invites[i] = _invites[i].withState(state);
  }

  @override
  Future<void> withdrawInvite(String inviteId) async {
    final invite = _invites.firstWhere((i) => i.id == inviteId);
    _own(_inviteEvents[inviteId]!);
    if (invite.state != InviteState.pending) {
      throw ApiFailure('Not pending', status: 409, code: 'invite_not_pending');
    }
    _setInvite(inviteId, InviteState.withdrawn);
  }

  @override
  Future<PagedPage<EventInvite>> myInvitesPage({
    InviteState? state,
    String? cursor,
  }) async => pageOfList(<EventInvite>[
    for (final i in _invites)
      if (_inviteeOf[i.id] == viewer && (state == null || i.state == state)) i,
  ], cursor);

  EventInvite _answer(String id, InviteState state) {
    final invite = _invites.firstWhere((i) => i.id == id);
    if (_inviteeOf[id] != viewer) {
      throw ApiFailure('Not yours', status: 404, code: 'not_found');
    }
    if (invite.state != InviteState.pending) {
      throw ApiFailure('Not pending', status: 409, code: 'invite_not_pending');
    }
    _setInvite(id, state);
    return _invites.firstWhere((i) => i.id == id);
  }

  @override
  Future<EventInvite> acceptInvite(String inviteId) async {
    final person = sampleOf(viewer);
    final answered = _answer(inviteId, InviteState.accepted);
    final i = _invites.indexWhere((e) => e.id == inviteId);
    return _invites[i] = EventInvite(
      id: answered.id,
      state: answered.state,
      message: answered.message,
      createdAt: answered.createdAt,
      event: answered.event,
      invitee: EventPerson(
        id: 'acc-$viewer',
        username: viewer,
        displayName: person.displayName,
        avatarAsset: person.avatarAsset,
        isDesigner: true,
      ),
    );
  }

  @override
  Future<EventInvite> declineInvite(String inviteId) async =>
      _answer(inviteId, InviteState.declined);

  @override
  Future<String> uploadCover(
    String source, {
    void Function(double fraction)? onProgress,
    void Function()? onSafetyCheckStarting,
  }) async => source;

  @override
  Future<List<String>> attendees(String id) async => <String>[
    'obi.nnamdi',
    'chinedu.ok',
    'lerato.dlm',
  ];

  @override
  Future<PagedPage<EventAttendee>> guestsPage(
    String id, {
    required bool going,
    String? cursor,
  }) async {
    const names = <String>['obi.nnamdi', 'chinedu.ok', 'lerato.dlm'];
    return pageOfList(<EventAttendee>[
      if (going)
        for (final n in names)
          EventAttendee(
            id: 'acc-$n',
            username: n,
            displayName: sampleOf(n).displayName,
            avatarAsset: sampleOf(n).avatarAsset,
            going: true,
            isDesigner: sampleOf(n).isDesigner,
          ),
    ], cursor);
  }

  @override
  Future<String> calendar(String id) async {
    final e = await event(id);
    return 'BEGIN:VCALENDAR\r\nVERSION:2.0\r\nBEGIN:VEVENT\r\n'
        'UID:$id@apparule\r\nSUMMARY:${e.title}\r\nEND:VEVENT\r\n'
        'END:VCALENDAR\r\n';
  }

  @override
  Future<List<FashionWeek>> fashionWeeks() async => <FashionWeek>[
    for (final w in sampleFashionWeeks)
      FashionWeek(
        id: w.id,
        name: w.name,
        city: w.city,
        first: w.first,
        last: w.last,
        coverAsset: sampleLookAsset(w.still),
      ),
  ];

  @override
  Future<PagedPage<FashionWeek>> fashionWeeksPage({String? cursor}) async =>
      pageOfList(await fashionWeeks(), cursor);

  @override
  Future<FashionWeek> fashionWeek(String id) async {
    final week = (await fashionWeeks()).firstWhere((w) => w.id == id);
    // The strip is on the week's own page only, as the API sends it.
    if (id != 'fw-afw-nigeria') return week;
    const slugs = <(FashionWeekPictureKind, String)>[
      (FashionWeekPictureKind.runway, 'aisha-embroidered-kaftan'),
      (FashionWeekPictureKind.frontRow, 'adaora-velvet-cape'),
      (FashionWeekPictureKind.pit, 'adaora-corset-gown'),
      (FashionWeekPictureKind.backstage, 'adaora-lace-aso-ebi'),
    ];
    return FashionWeek(
      id: week.id,
      name: week.name,
      city: week.city,
      first: week.first,
      last: week.last,
      coverAsset: week.coverAsset,
      pictures: <FashionWeekPicture>[
        for (final (kind, slug) in slugs)
          FashionWeekPicture(kind: kind, url: sampleLookAsset(slug)),
      ],
    );
  }
}

class _Order {
  _Order({
    required this.id,
    required this.eventId,
    required this.tierId,
    required this.quantity,
    required this.amountMinor,
    required this.currency,
    required this.reference,
  });

  final String id;
  final String eventId;
  final String tierId;
  final int quantity;
  final int amountMinor;
  final String currency;
  final String reference;
  TicketOrderStatus status = TicketOrderStatus.pending;
  final List<Ticket> tickets = <Ticket>[];
}
