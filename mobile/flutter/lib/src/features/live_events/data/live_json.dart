import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/features/live_events/data/live_scale_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/domain/live_scale.dart';

/// One stream payload as the domain stream. A stream with no cover shows its
/// host's avatar as the still.
LiveStream liveStreamFromJson(Map<String, dynamic> json) {
  final host = AccountRef.fromJson(mapOf(json['host']));
  final state = switch (json['status']) {
    'live' => LiveState.live,
    'scheduled' || 'preparing' => LiveState.upcoming,
    _ => LiveState.ended,
  };
  return LiveStream(
    id: json['id'] as String,
    host: host.username,
    hostName: host.displayName,
    hostAvatarAsset: host.avatar,
    title: json['title'] as String? ?? '',
    state: state,
    posterAsset: json['cover_url'] as String? ?? host.avatar,
    watching: (json['viewers'] as num?)?.toInt() ?? 0,
    peak: 0,
    startsAt: json['scheduled_at'] == null
        ? (json['started_at'] == null ? null : timeOf(json['started_at']))
        : timeOf(json['scheduled_at']),
    eventId: json['event_id'] as String?,
    manifestUrl: manifestUrlOf(json),
    reactions: <String, int>{
      for (final e in mapOf(json['reactions']).entries)
        e.key: (e.value as num?)?.toInt() ?? 0,
    },
    hostId: host.id,
    commentsEnabled: json['comments_enabled'] as bool? ?? true,
    lookPostId: json['look_post_id'] as String?,
    access: json['access'] == 'ticketed'
        ? LiveAccess.ticketed
        : LiveAccess.free,
    load: liveLoadFromJson(json['load']),
    currentLookId: json['current_look_id'] as String?,
  );
}

/// The manifest URL of a payload's `playback`, when it carries one.
String? manifestUrlOf(Map<String, dynamic> json) =>
    mapOf(json['playback'])['manifest_url'] as String?;

/// A replay Reel as a stream row in the replay state.
LiveStream replayFromJson(Map<String, dynamic> json) {
  final host = AccountRef.fromJson(mapOf(json['designer']));
  final playback = mapOf(json['playback']);
  final media = listOf(json['media']);
  return LiveStream(
    id: json['id'] as String,
    host: host.username,
    hostName: host.displayName,
    hostAvatarAsset: host.avatar,
    title: json['caption'] as String? ?? '',
    state: LiveState.replay,
    posterAsset:
        playback['poster_url'] as String? ??
        (media.isEmpty ? host.avatar : media.first['url'] as String? ?? ''),
    watching: (json['view_count'] as num?)?.toInt() ?? 0,
    peak: (json['view_count'] as num?)?.toInt() ?? 0,
    startsAt: json['created_at'] == null ? null : timeOf(json['created_at']),
  );
}

/// One live comment as the domain comment; [hostId] marks the host's own.
LiveComment liveCommentFromJson(
  Map<String, dynamic> json, {
  required String hostId,
}) {
  final author = AccountRef.fromJson(mapOf(json['author']));
  return LiveComment(
    id: json['id'] as String,
    author: author.username,
    authorId: author.id,
    avatarAsset: author.avatar,
    text: json['body'] as String? ?? '',
    at: timeOf(json['created_at']),
    isHost: author.id == hostId,
    pressVerified: author.pressVerified,
    buyerVerified: author.buyerVerified,
  );
}

/// One event payload as the domain event.
Event eventFromJson(Map<String, dynamic> json) {
  final host = AccountRef.maybe(json['host']);
  final venue = mapOf(json['venue']);
  final week = mapOf(json['fashion_week']);
  return Event(
    id: json['id'] as String,
    title: json['title'] as String? ?? '',
    host: host?.username ?? '',
    hostName: host?.displayName ?? '',
    coverAsset: json['cover_url'] as String? ?? '',
    startsAt: timeOf(json['starts_at']),
    venue: venue['name'] as String? ?? '',
    city: venue['city'] as String? ?? '',
    going: (json['going_count'] as num?)?.toInt() ?? 0,
    fashionWeekId: week['slug'] as String?,
    rsvp: switch (mapOf(json['my_rsvp'])['state']) {
      'going' => Rsvp.going,
      'interested' => Rsvp.interested,
      _ => Rsvp.notGoing,
    },
    description: json['description'] as String? ?? '',
    interested: (json['interested_count'] as num?)?.toInt() ?? 0,
    status: _eventStatus(json),
    endsAt: json['ends_at'] == null ? null : timeOf(json['ends_at']),
    online: json['online'] as bool? ?? false,
    hostId: host?.id ?? '',
    hostAvatarAsset: host?.avatar ?? '',
    hostIsDesigner: host?.isDesigner ?? true,
    hostFollowed: json['host_followed'] as bool? ?? false,
    isHost: json['is_host'] as bool? ?? false,
    liveId: mapOf(json['live'])['stream_id'] as String?,
    replayPostId: mapOf(json['live'])['replay_post_id'] as String?,
    liveAccess: switch (mapOf(json['live'])['access']) {
      'ticketed' => LiveAccess.ticketed,
      'free' => LiveAccess.free,
      _ => null,
    },
    shareUrl: json['share_url'] as String? ?? '',
    ticketing: json['ticketing'] is Map<String, dynamic>
        ? eventTicketingFromJson(mapOf(json['ticketing']))
        : null,
    lineup: <EventPerson>[
      for (final person in listOf(json['lineup'])) eventPersonFromJson(person),
    ],
    myInvite: json['my_invite'] is Map<String, dynamic>
        ? EventInviteRef(
            id: mapOf(json['my_invite'])['id'] as String,
            state: inviteStateOf(mapOf(json['my_invite'])['state']),
          )
        : null,
    timezone: json['timezone'] as String? ?? eventDefaultTimezone,
    country: venue['country'] as String? ?? '',
    guestListVisible: json['guest_list_visible'] as bool? ?? false,
    canSeeGuestList: json['can_see_guest_list'] as bool? ?? false,
    pressKitPublished: json['press_kit_published'] as bool? ?? false,
  );
}

/// A person payload (`PersonRef`) as an event person.
EventPerson eventPersonFromJson(Map<String, dynamic> json) {
  final who = AccountRef.fromJson(json);
  return EventPerson(
    id: who.id,
    username: who.username,
    displayName: who.displayName,
    avatarAsset: who.avatar,
    isDesigner: who.isDesigner,
  );
}

EventTicketing eventTicketingFromJson(Map<String, dynamic> json) =>
    EventTicketing(
      fromMinor: (json['from_minor'] as num?)?.toInt() ?? 0,
      currency: json['currency'] as String? ?? '',
      soldOut: json['sold_out'] as bool? ?? false,
      hasTiers: json['has_tiers'] as bool? ?? true,
    );

/// An invite's state word as its enum; an unknown word reads as pending.
InviteState inviteStateOf(Object? value) => switch (value) {
  'accepted' => InviteState.accepted,
  'declined' => InviteState.declined,
  'withdrawn' => InviteState.withdrawn,
  _ => InviteState.pending,
};

/// An event as another record names it (an invite, a ticket).
EventSummary eventSummaryFromJson(Map<String, dynamic> json) {
  final venue = mapOf(json['venue']);
  return EventSummary(
    id: json['id'] as String,
    title: json['title'] as String? ?? '',
    startsAt: timeOf(json['starts_at']),
    endsAt: json['ends_at'] == null ? null : timeOf(json['ends_at']),
    coverAsset: json['cover_url'] as String? ?? '',
    venue: venue['name'] as String? ?? '',
    city: venue['city'] as String? ?? '',
    host: json['host'] is Map<String, dynamic>
        ? eventPersonFromJson(mapOf(json['host']))
        : null,
  );
}

/// One invite, read by its host (with the invitee) or by its invitee (with
/// the event).
EventInvite eventInviteFromJson(Map<String, dynamic> json) {
  final who = json['invitee'] ?? json['designer'] ?? json['account'];
  return EventInvite(
    id: json['id'] as String,
    state: inviteStateOf(json['state']),
    message: json['message'] as String? ?? '',
    createdAt: json['created_at'] == null ? null : timeOf(json['created_at']),
    invitee: who is Map<String, dynamic> ? eventPersonFromJson(who) : null,
    event: json['event'] is Map<String, dynamic>
        ? eventSummaryFromJson(mapOf(json['event']))
        : null,
  );
}

TicketTier ticketTierFromJson(Map<String, dynamic> json) {
  final quantity = (json['quantity'] as num?)?.toInt() ?? 0;
  final sold = (json['sold'] as num?)?.toInt() ?? 0;
  return TicketTier(
    id: json['id'] as String,
    eventId: json['event_id'] as String? ?? '',
    name: json['name'] as String? ?? '',
    priceMinor: (json['price_minor'] as num?)?.toInt() ?? 0,
    currency: json['currency'] as String? ?? '',
    quantity: quantity,
    sold: sold,
    remaining: (json['remaining'] as num?)?.toInt() ?? quantity - sold,
  );
}

TicketOrder ticketOrderFromJson(Map<String, dynamic> json) => TicketOrder(
  id: json['id'] as String,
  status: switch (json['status']) {
    'paid' => TicketOrderStatus.paid,
    'failed' => TicketOrderStatus.failed,
    'refunded' => TicketOrderStatus.refunded,
    _ => TicketOrderStatus.pending,
  },
  quantity: (json['quantity'] as num?)?.toInt() ?? 1,
  amountMinor: (json['amount_minor'] as num?)?.toInt() ?? 0,
  currency: json['currency'] as String? ?? '',
  reference: json['reference'] as String? ?? '',
  tier: json['tier'] is Map<String, dynamic>
      ? ticketTierFromJson(mapOf(json['tier']))
      : null,
);

/// The answer of `POST /events/{id}/tickets/checkout`.
TicketCheckout ticketCheckoutFromJson(Map<String, dynamic> json) {
  final checkout = mapOf(json['checkout']);
  return TicketCheckout(
    order: ticketOrderFromJson(mapOf(json['order'])),
    provider: checkout['provider'] as String? ?? '',
    url: checkout['url'] as String?,
    tickets: <Ticket>[
      for (final ticket in listOf(json['tickets'])) ticketFromJson(ticket),
    ],
  );
}

Ticket ticketFromJson(Map<String, dynamic> json) =>
    Ticket(id: json['id'] as String, code: json['code'] as String? ?? '');

TicketVerification ticketVerificationFromJson(Map<String, dynamic> json) =>
    TicketVerification(
      order: ticketOrderFromJson(mapOf(json['order'])),
      tickets: <Ticket>[
        for (final ticket in listOf(json['tickets'])) ticketFromJson(ticket),
      ],
    );

MyTicket myTicketFromJson(Map<String, dynamic> json) => MyTicket(
  ticket: ticketFromJson(mapOf(json['ticket'])),
  order: ticketOrderFromJson(mapOf(json['order'])),
  event: eventSummaryFromJson(mapOf(json['event'])),
);

TicketSales ticketSalesFromJson(Map<String, dynamic> json) => TicketSales(
  sold: (json['sold'] as num?)?.toInt() ?? 0,
  grossMinor: (json['gross_minor'] as num?)?.toInt() ?? 0,
  currency: json['currency'] as String? ?? '',
  byTier: <TierSales>[
    for (final row in listOf(json['by_tier']))
      TierSales(
        tierId: mapOf(row['tier'])['id'] as String? ?? '',
        name: mapOf(row['tier'])['name'] as String? ?? '',
        sold: (row['sold'] as num?)?.toInt() ?? 0,
        grossMinor: (row['gross_minor'] as num?)?.toInt() ?? 0,
      ),
  ],
);

/// The event's day state: cancelled by the host, live while its stream is,
/// ended once its end passed, upcoming otherwise.
EventStatus _eventStatus(Map<String, dynamic> json) {
  if (json['status'] == 'cancelled') return EventStatus.cancelled;
  if (json['status'] == 'draft') return EventStatus.draft;
  if (mapOf(json['live'])['status'] == 'live') return EventStatus.live;
  final ends = json['ends_at'];
  if (ends is String && DateTime.parse(ends).isBefore(DateTime.now())) {
    return EventStatus.ended;
  }
  return EventStatus.upcoming;
}

/// The host's own summary of a finished live.
LiveSummary liveSummaryFromJson(Map<String, dynamic> json) {
  final replay = mapOf(json['replay']);
  return LiveSummary(
    durationSeconds: (json['duration_s'] as num?)?.toInt() ?? 0,
    peak: (json['peak_viewers'] as num?)?.toInt() ?? 0,
    unique: (json['unique_viewers'] as num?)?.toInt() ?? 0,
    comments: (json['comment_count'] as num?)?.toInt() ?? 0,
    hearts: (json['heart_count'] as num?)?.toInt() ?? 0,
    newFollowers: (json['new_followers'] as num?)?.toInt() ?? 0,
    replay: switch (replay['state']) {
      'ready' => ReplayState.ready,
      'processing' => ReplayState.processing,
      'published' => ReplayState.published,
      'failed' => ReplayState.failed,
      _ => ReplayState.none,
    },
    replayPostId: replay['post_id'] as String?,
    replayHidden: replay['hidden'] as bool? ?? false,
    cut: json['status'] == 'cut',
  );
}

/// One guest of an event.
EventAttendee eventAttendeeFromJson(Map<String, dynamic> json) {
  final who = AccountRef.fromJson(mapOf(json['account']));
  return EventAttendee(
    id: who.id,
    username: who.username,
    displayName: who.displayName,
    avatarAsset: who.avatar,
    going: json['state'] == 'going',
    isDesigner: who.isDesigner,
    following: json['followed'] as bool? ?? false,
    city: json['city'] as String? ?? '',
  );
}

/// One fashion week payload as the domain week; its id is its slug, the
/// key the API reads it by.
FashionWeek fashionWeekFromJson(Map<String, dynamic> json) => FashionWeek(
  id: json['slug'] as String,
  name: json['name'] as String,
  city: json['city'] as String? ?? '',
  country: json['country'] as String? ?? '',
  first: DateTime.parse(json['starts_on'] as String),
  last: DateTime.parse(json['ends_on'] as String),
  coverAsset: json['cover_url'] as String? ?? '',
  pictures: <FashionWeekPicture>[
    for (final p in (json['pictures'] as List<dynamic>? ?? const <dynamic>[]))
      ?fashionWeekPictureFromJson(mapOf(p)),
  ],
);

/// One strip picture; a slot this app does not know is left out.
FashionWeekPicture? fashionWeekPictureFromJson(Map<String, dynamic> json) {
  final kind = switch (json['kind']) {
    'runway' => FashionWeekPictureKind.runway,
    'front_row' => FashionWeekPictureKind.frontRow,
    'pit' => FashionWeekPictureKind.pit,
    'backstage' => FashionWeekPictureKind.backstage,
    _ => null,
  };
  final url = json['url'] as String?;
  if (kind == null || url == null || url.isEmpty) return null;
  return FashionWeekPicture(kind: kind, url: url);
}
