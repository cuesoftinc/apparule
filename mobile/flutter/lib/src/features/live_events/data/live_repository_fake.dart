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
        ),
      );
    }
  }

  final String viewer;
  final List<Event> _events = <Event>[];

  @override
  Future<List<Event>> events({String? fashionWeekId}) async => <Event>[
    for (final e in _events)
      if (fashionWeekId == null || e.fashionWeekId == fashionWeekId) e,
  ]..sort((a, b) => a.startsAt.compareTo(b.startsAt));

  @override
  Future<Event> event(String id) async => _events.firstWhere((e) => e.id == id);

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
    bool online = false,
    String? coverMediaId,
  }) async {
    final host = sampleOf(viewer);
    final event = Event(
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
    );
    _events.add(event);
    return event;
  }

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
  Future<List<EventAttendee>> guests(String id, {required bool going}) async {
    const names = <String>['obi.nnamdi', 'chinedu.ok', 'lerato.dlm'];
    return <EventAttendee>[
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
    ];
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
  Future<FashionWeek> fashionWeek(String id) async =>
      (await fashionWeeks()).firstWhere((w) => w.id == id);
}
