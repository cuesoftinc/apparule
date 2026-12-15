import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/live_events/data/live_json.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/data/live_scale_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:dio/dio.dart';

/// The real live calls over `/api/v1` (api.md §2.9): the Live ring and the
/// Runways list, one stream (counting the viewer once on join), its comments,
/// and a designer going live and ending.
class LiveRepositoryApi implements LiveRepository {
  LiveRepositoryApi({required this._dio, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  /// A signed manifest lasts an hour on the server; one is reused for less.
  static const Duration manifestMaxAge = Duration(minutes: 45);

  final Dio _dio;
  final DateTime Function() _now;
  final Map<String, String> _hostIds = <String, String>{};
  final Map<String, ({String url, DateTime at})> _manifests =
      <String, ({String url, DateTime at})>{};

  @override
  Future<List<LiveStream>> liveNow() async => (await livePage()).items;

  @override
  Future<PagedPage<LiveStream>> livePage({String? cursor}) =>
      mapApiErrors(() async {
        final response = await _dio.get<Map<String, dynamic>>(
          '/api/v1/live',
          queryParameters: <String, Object?>{'limit': 20, 'cursor': ?cursor},
        );
        final data = response.data ?? const <String, dynamic>{};
        for (final json in <Map<String, dynamic>>[
          ...listOf(data['now']),
          ...listOf(data['upcoming']),
        ]) {
          _hostIds[json['id'] as String] = AccountRef.fromJson(
            mapOf(json['host']),
          ).id;
        }
        return PagedPage<LiveStream>(<LiveStream>[
          for (final json in listOf(data['now'])) liveStreamFromJson(json),
          for (final json in listOf(data['upcoming'])) liveStreamFromJson(json),
          for (final json in listOf(data['replays'])) replayFromJson(json),
        ], data['next_cursor'] as String?);
      });

  @override
  Future<LiveStream> stream(String id) => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/live/$id');
    final json = response.data!;
    _hostIds[id] = AccountRef.fromJson(mapOf(json['host'])).id;
    final stream = liveStreamFromJson(json);
    if (stream.state != LiveState.live) return stream;
    final kept = _manifests[id];
    if (kept != null && _now().difference(kept.at) < manifestMaxAge) {
      return stream.withManifest(kept.url);
    }
    _manifests.remove(id);
    final Response<Map<String, dynamic>> joined;
    try {
      joined = await _dio.post<Map<String, dynamic>>('/api/v1/live/$id/join');
    } on DioException catch (error) {
      if (_ticketRequired(error)) {
        throw LiveTicketRequired(
          'This show needs a ticket',
          eventId: stream.eventId,
          title: stream.title,
        );
      }
      rethrow;
    }
    final url = manifestUrlOf(joined.data ?? const <String, dynamic>{});
    if (url == null || url.isEmpty) return stream;
    _manifests[id] = (url: url, at: _now());
    return stream.withManifest(url);
  });

  static bool _ticketRequired(DioException error) {
    final body = error.response?.data;
    if (error.response?.statusCode != 403 || body is! Map) return false;
    final err = body['error'];
    final details = err is Map ? err['details'] : null;
    return details is Map && details['reason'] == 'ticket_required';
  }

  Future<String> _hostId(String id) async {
    final known = _hostIds[id];
    if (known != null) return known;
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/live/$id');
    return _hostIds[id] = AccountRef.fromJson(mapOf(response.data!['host'])).id;
  }

  @override
  Future<List<LiveComment>> comments(String id) => mapApiErrors(() async {
    final host = await _hostId(id);
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/live/$id/comments',
      queryParameters: const <String, Object?>{'limit': 100},
    );
    return <LiveComment>[
      for (final json in listOf(response.data?['items']))
        liveCommentFromJson(json, hostId: host),
    ];
  });

  @override
  Future<LiveComment> sendComment(String id, String text) =>
      mapApiErrors(() async {
        final host = await _hostId(id);
        final response = await _dio.post<Map<String, dynamic>>(
          '/api/v1/live/$id/comments',
          data: <String, Object?>{'body': text},
        );
        return liveCommentFromJson(response.data!, hostId: host);
      });

  @override
  Future<LiveStream> goLive({
    required String title,
    String? lookPostId,
    String? eventId,
    bool allowComments = true,
  }) => mapApiErrors(() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/live',
      data: <String, Object?>{
        'title': title,
        'look_post_id': ?lookPostId,
        'event_id': ?eventId,
        if (!allowComments) 'allow_comments': false,
      },
    );
    return liveStreamFromJson(response.data!);
  });

  @override
  Future<LiveIngest?> ingest(String id) => mapApiErrors(() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/live/$id/ingest',
    );
    final data = response.data;
    if (response.statusCode == 202 || data == null || data.isEmpty) return null;
    return LiveIngest(
      url: data['url'] as String,
      streamKey: data['stream_key'] as String,
    );
  });

  @override
  Future<LiveStream> start(String id) => mapApiErrors(() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/live/$id/start',
    );
    return liveStreamFromJson(response.data!);
  });

  @override
  Future<LiveStream> end(String id) => mapApiErrors(() async {
    await _dio.post<void>('/api/v1/live/$id/end');
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/live/$id');
    return liveStreamFromJson(response.data!);
  });

  @override
  Future<LiveSummary> summary(String id) => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/live/$id/summary',
    );
    return liveSummaryFromJson(response.data!);
  });

  @override
  Future<void> react(String id, String kind, {int count = 1}) => mapApiErrors(
    () => _dio.post<void>(
      '/api/v1/live/$id/reactions',
      data: <String, Object?>{'kind': kind, 'count': count},
    ),
  );

  @override
  Future<void> publishReplay(String id) =>
      mapApiErrors(() => _dio.post<void>('/api/v1/live/$id/replay'));

  @override
  Future<void> setReplayHidden(String postId, {required bool hidden}) =>
      mapApiErrors(
        () => _dio.put<void>(
          '/api/v1/posts/$postId/hidden',
          data: <String, dynamic>{'hidden': hidden},
        ),
      );

  @override
  Future<void> deleteReplay(String postId) =>
      mapApiErrors(() => _dio.delete<void>('/api/v1/posts/$postId'));
}

/// The real event calls over `/api/v1` (api.md §2.9): the events list, one
/// event, RSVP, creating an event, attendees and fashion weeks. A fashion
/// week's id is its slug.
class EventRepositoryApi implements EventRepository {
  EventRepositoryApi({required this._dio, MediaUploader? uploader})
    : _uploader = uploader ?? MediaUploader(_dio);

  final Dio _dio;
  final MediaUploader _uploader;

  @override
  Future<String> uploadCover(
    String source, {
    void Function(double fraction)? onProgress,
    void Function()? onSafetyCheckStarting,
  }) => mapApiErrors(
    () => _uploader.upload(
      UploadSource(source),
      kind: 'event_cover',
      onProgress: onProgress,
      onSafetyCheckStarting: onSafetyCheckStarting,
    ),
  );

  @override
  Future<List<Event>> events({String? fashionWeekId}) => mapApiErrors(
    () async => <Event>[
      for (final json in await fetchAll(
        _dio,
        '/api/v1/events',
        query: <String, Object?>{'fashion_week': ?fashionWeekId},
      ))
        eventFromJson(json),
    ],
  );

  @override
  Future<PagedPage<Event>> eventsPage({
    String? fashionWeekId,
    String? cursor,
  }) => _page(
    '/api/v1/events',
    eventFromJson,
    query: <String, Object?>{'fashion_week': ?fashionWeekId},
    cursor: cursor,
  );

  Future<PagedPage<T>> _page<T>(
    String path,
    T Function(Map<String, dynamic> json) from, {
    Map<String, Object?> query = const <String, Object?>{},
    String? cursor,
  }) => mapApiErrors(() async {
    final page = await fetchPage(
      _dio,
      path,
      query: query,
      cursor: cursor,
      limit: 20,
    );
    return PagedPage<T>(<T>[
      for (final json in page.items) from(json),
    ], page.nextCursor);
  });

  @override
  Future<Event> event(String id) => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>('/api/v1/events/$id');
    return eventFromJson(response.data!);
  });

  @override
  Future<Event> rsvp(String id, Rsvp value) => mapApiErrors(() async {
    if (value == Rsvp.notGoing) {
      await _dio.delete<void>('/api/v1/events/$id/rsvp');
      return event(id);
    }
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/events/$id/rsvp',
      data: <String, Object?>{
        'state': value == Rsvp.going ? 'going' : 'interested',
      },
    );
    return eventFromJson(response.data!);
  });

  Map<String, Object?> _eventBody({
    required String title,
    required DateTime startsAt,
    required String venue,
    required String city,
    required DateTime? endsAt,
    required String description,
    required String? fashionWeekId,
    required String timezone,
    required String country,
    required bool guestListVisible,
    required bool online,
    required String? coverMediaId,
  }) => <String, Object?>{
    'title': title,
    'description': description,
    'starts_at': startsAt.toUtc().toIso8601String(),
    'ends_at': (endsAt ?? startsAt.add(const Duration(hours: 2)))
        .toUtc()
        .toIso8601String(),
    'timezone': timezone,
    'guest_list_visible': guestListVisible,
    if (online)
      'online': true
    else
      'venue': <String, Object?>{
        'name': venue,
        'city': city,
        'country': country,
      },
    'fashion_week': ?fashionWeekId,
    'cover_media_id': ?coverMediaId,
  };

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
  }) => mapApiErrors(() async {
    final body = _eventBody(
      title: title,
      startsAt: startsAt,
      venue: venue,
      city: city,
      endsAt: endsAt,
      description: description,
      fashionWeekId: fashionWeekId,
      timezone: timezone,
      country: country,
      guestListVisible: guestListVisible,
      online: online,
      coverMediaId: coverMediaId,
    );
    if (description.isEmpty) body.remove('description');
    final created = await _dio.post<Map<String, dynamic>>(
      '/api/v1/events',
      data: <String, Object?>{'kind': 'runway_show', ...body},
    );
    if (!publish) return eventFromJson(created.data!);
    final id = created.data!['id'] as String;
    final published = await _dio.patch<Map<String, dynamic>>(
      '/api/v1/events/$id',
      data: <String, Object?>{'status': 'published'},
    );
    return eventFromJson(published.data ?? created.data!);
  });

  @override
  Future<List<Event>> myEvents() => mapApiErrors(
    () async => <Event>[
      for (final json in await fetchAll(
        _dio,
        '/api/v1/events',
        query: const <String, Object?>{'mine': 1},
      ))
        eventFromJson(json),
    ],
  );

  @override
  Future<PagedPage<Event>> myEventsPage({String? cursor}) async {
    final page = await _page<Event>(
      '/api/v1/events',
      eventFromJson,
      query: const <String, Object?>{'mine': 1},
      cursor: cursor,
    );
    return page;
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
  }) => mapApiErrors(() async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/api/v1/events/$id',
      data: _eventBody(
        title: title,
        startsAt: startsAt,
        venue: venue,
        city: city,
        endsAt: endsAt,
        description: description,
        fashionWeekId: fashionWeekId,
        timezone: timezone,
        country: country,
        guestListVisible: guestListVisible,
        online: online,
        coverMediaId: coverMediaId,
      ),
    );
    return eventFromJson(response.data!);
  });

  Future<Event> _status(String id, String status) => mapApiErrors(() async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/api/v1/events/$id',
      data: <String, Object?>{'status': status},
    );
    return eventFromJson(response.data!);
  });

  @override
  Future<Event> publish(String id) => _status(id, 'published');

  @override
  Future<Event> cancel(String id) => _status(id, 'cancelled');

  @override
  Future<void> deleteDraft(String id) =>
      mapApiErrors(() => _dio.delete<void>('/api/v1/events/$id'));

  @override
  Future<List<TicketTier>> ticketTiers(String eventId) => mapApiErrors(
    () async => <TicketTier>[
      for (final json in await fetchAll(
        _dio,
        '/api/v1/events/$eventId/ticket-tiers',
      ))
        ticketTierFromJson(json),
    ],
  );

  @override
  Future<TicketTier> createTier(
    String eventId, {
    required String name,
    required int priceMinor,
    required String currency,
    required int quantity,
  }) => mapApiErrors(() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/events/$eventId/ticket-tiers',
      data: <String, Object?>{
        'name': name,
        'price_minor': priceMinor,
        'currency': currency,
        'quantity': quantity,
      },
    );
    return ticketTierFromJson(response.data!);
  });

  @override
  Future<TicketTier> updateTier(
    String tierId, {
    required String name,
    required int priceMinor,
    required int quantity,
  }) => mapApiErrors(() async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/api/v1/ticket-tiers/$tierId',
      data: <String, Object?>{
        'name': name,
        'price_minor': priceMinor,
        'quantity': quantity,
      },
    );
    return ticketTierFromJson(response.data!);
  });

  @override
  Future<void> deleteTier(String tierId) =>
      mapApiErrors(() => _dio.delete<void>('/api/v1/ticket-tiers/$tierId'));

  @override
  Future<TicketSales> sales(String eventId) => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/events/$eventId/sales',
    );
    return ticketSalesFromJson(response.data!);
  });

  @override
  Future<TicketCheckout> checkout(
    String eventId, {
    required String tierId,
    required int quantity,
  }) => mapApiErrors(() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/events/$eventId/tickets/checkout',
      options: Options(
        headers: <String, Object?>{
          'Idempotency-Key':
              'ticket-$tierId-$quantity-'
              '${DateTime.now().microsecondsSinceEpoch}',
        },
      ),
      data: <String, Object?>{'tier_id': tierId, 'quantity': quantity},
    );
    return ticketCheckoutFromJson(response.data!);
  });

  @override
  Future<TicketVerification> verifyPayment(
    String orderId, {
    String? reference,
  }) => mapApiErrors(() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/ticket-orders/$orderId/verify-payment',
      data: <String, Object?>{'reference': ?reference},
    );
    return ticketVerificationFromJson(response.data!);
  });

  @override
  Future<PagedPage<MyTicket>> myTicketsPage({String? cursor}) =>
      _page<MyTicket>('/api/v1/me/tickets', myTicketFromJson, cursor: cursor);

  @override
  Future<EventInvite> inviteDesigner(
    String eventId, {
    required String username,
    String message = '',
  }) => mapApiErrors(() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/events/$eventId/invites',
      data: <String, Object?>{
        'username': username,
        if (message.isNotEmpty) 'message': message,
      },
    );
    return eventInviteFromJson(response.data!);
  });

  @override
  Future<PagedPage<EventInvite>> eventInvitesPage(
    String eventId, {
    String? cursor,
  }) => _page<EventInvite>(
    '/api/v1/events/$eventId/invites',
    eventInviteFromJson,
    cursor: cursor,
  );

  @override
  Future<void> withdrawInvite(String inviteId) =>
      mapApiErrors(() => _dio.delete<void>('/api/v1/event-invites/$inviteId'));

  @override
  Future<PagedPage<EventInvite>> myInvitesPage({
    InviteState? state,
    String? cursor,
  }) => _page<EventInvite>(
    '/api/v1/me/event-invites',
    eventInviteFromJson,
    query: <String, Object?>{'state': ?state?.name},
    cursor: cursor,
  );

  Future<EventInvite> _respond(String inviteId, String answer) =>
      mapApiErrors(() async {
        final response = await _dio.post<Map<String, dynamic>>(
          '/api/v1/event-invites/$inviteId/$answer',
        );
        final data = response.data;
        return data == null || data.isEmpty
            ? EventInvite(
                id: inviteId,
                state: answer == 'accept'
                    ? InviteState.accepted
                    : InviteState.declined,
              )
            : eventInviteFromJson(data);
      });

  @override
  Future<EventInvite> acceptInvite(String inviteId) =>
      _respond(inviteId, 'accept');

  @override
  Future<EventInvite> declineInvite(String inviteId) =>
      _respond(inviteId, 'decline');

  @override
  Future<List<String>> attendees(String id) => mapApiErrors(
    () async => <String>[
      for (final json in await fetchAll(_dio, '/api/v1/events/$id/attendees'))
        AccountRef.fromJson(mapOf(json['account'])).username,
    ],
  );

  @override
  Future<PagedPage<EventAttendee>> guestsPage(
    String id, {
    required bool going,
    String? cursor,
  }) => _page<EventAttendee>(
    '/api/v1/events/$id/attendees',
    eventAttendeeFromJson,
    query: <String, Object?>{'state': going ? 'going' : 'interested'},
    cursor: cursor,
  );

  @override
  Future<String> calendar(String id) => mapApiErrors(() async {
    final response = await _dio.get<String>(
      '/api/v1/events/$id.ics',
      options: Options(responseType: ResponseType.plain),
    );
    return response.data ?? '';
  });

  @override
  Future<List<FashionWeek>> fashionWeeks() => mapApiErrors(
    () async => <FashionWeek>[
      for (final json in await fetchAll(_dio, '/api/v1/fashion-weeks'))
        fashionWeekFromJson(json),
    ],
  );

  @override
  Future<PagedPage<FashionWeek>> fashionWeeksPage({String? cursor}) =>
      _page<FashionWeek>(
        '/api/v1/fashion-weeks',
        fashionWeekFromJson,
        cursor: cursor,
      );

  @override
  Future<FashionWeek> fashionWeek(String id) => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/fashion-weeks/$id',
    );
    return fashionWeekFromJson(response.data!);
  });
}
