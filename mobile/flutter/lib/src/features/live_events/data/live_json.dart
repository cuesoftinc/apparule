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
    avatarAsset: author.avatar,
    text: json['body'] as String? ?? '',
    at: timeOf(json['created_at']),
    isHost: author.id == hostId,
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
    shareUrl: json['share_url'] as String? ?? '',
  );
}

/// The event's day state: cancelled by the host, live while its stream is,
/// ended once its end passed, upcoming otherwise.
EventStatus _eventStatus(Map<String, dynamic> json) {
  if (json['status'] == 'cancelled') return EventStatus.cancelled;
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
);
