import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';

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
  );
}

/// One fashion week payload as the domain week; its id is its slug, the
/// key the API reads it by.
FashionWeek fashionWeekFromJson(Map<String, dynamic> json) => FashionWeek(
  id: json['slug'] as String,
  name: json['name'] as String,
  city: json['city'] as String? ?? '',
  first: DateTime.parse(json['starts_on'] as String),
  last: DateTime.parse(json['ends_on'] as String),
  coverAsset: json['cover_url'] as String? ?? '',
);
