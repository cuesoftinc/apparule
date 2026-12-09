import 'package:apparule/src/features/live_events/domain/live_scale.dart';
import 'package:flutter/foundation.dart';

/// The state of a live stream.
enum LiveState { live, upcoming, replay, ended }

/// A live stream.
@immutable
class LiveStream {
  const LiveStream({
    required this.id,
    required this.host,
    required this.hostName,
    required this.hostAvatarAsset,
    required this.title,
    required this.state,
    required this.posterAsset,
    required this.watching,
    required this.peak,
    this.startsAt,
    this.lookPostId,
    this.eventId,
    this.manifestUrl,
    this.reactions = const <String, int>{},
    this.hostId = '',
    this.commentsEnabled = true,
    this.access = LiveAccess.free,
    this.load = LiveLoad.normal,
    this.currentLookId,
  });

  final String id;
  final String host;
  final String hostName;
  final String hostAvatarAsset;
  final String title;
  final LiveState state;
  final String posterAsset;
  final int watching;

  /// At least [watching] while live.
  final int peak;
  final DateTime? startsAt;
  final String? lookPostId;
  final String? eventId;

  /// The signed manifest a viewer plays, handed out by joining a live stream.
  final String? manifestUrl;

  /// The running reaction totals by kind (`heart`, `applause`, `fire`) while
  /// the stream is live; viewers read them with every poll.
  final Map<String, int> reactions;

  /// The host's account id; empty when the source does not say.
  final String hostId;

  /// False when the host turned the chat off.
  final bool commentsEnabled;

  /// Free, or ticketed (ticket holders, the host and staff watch).
  final LiveAccess access;

  /// How a crowded room has narrowed.
  final LiveLoad load;

  /// The look on the runway now.
  final String? currentLookId;

  /// This stream with [manifestUrl] set.
  LiveStream withManifest(String? manifestUrl) => LiveStream(
    id: id,
    host: host,
    hostName: hostName,
    hostAvatarAsset: hostAvatarAsset,
    title: title,
    state: state,
    posterAsset: posterAsset,
    watching: watching,
    peak: peak,
    startsAt: startsAt,
    lookPostId: lookPostId,
    eventId: eventId,
    manifestUrl: manifestUrl,
    reactions: reactions,
    hostId: hostId,
    commentsEnabled: commentsEnabled,
    access: access,
    load: load,
    currentLookId: currentLookId,
  );
}

/// A live chat comment.
@immutable
class LiveComment {
  const LiveComment({
    required this.id,
    required this.author,
    required this.avatarAsset,
    required this.text,
    required this.at,
    this.isHost = false,
  });

  final String id;
  final String author;
  final String avatarAsset;
  final String text;
  final DateTime at;
  final bool isHost;
}

/// The viewer's answer to an event.
enum Rsvp { notGoing, interested, going }

/// Where an event stands on its day.
enum EventStatus { upcoming, live, ended, cancelled }

/// A social event.
@immutable
class Event {
  const Event({
    required this.id,
    required this.title,
    required this.host,
    required this.hostName,
    required this.coverAsset,
    required this.startsAt,
    required this.venue,
    required this.city,
    required this.going,
    this.fashionWeekId,
    this.rsvp = Rsvp.notGoing,
    this.description = '',
    this.interested = 0,
    this.status = EventStatus.upcoming,
    this.endsAt,
    this.online = false,
    this.hostId = '',
    this.hostAvatarAsset = '',
    this.hostIsDesigner = true,
    this.hostFollowed = false,
    this.liveId,
    this.shareUrl = '',
    this.isHost = false,
  });

  final String id;
  final String title;
  final String host;
  final String hostName;
  final String coverAsset;
  final DateTime startsAt;
  final String venue;
  final String city;
  final int going;
  final String? fashionWeekId;
  final Rsvp rsvp;
  final String description;
  final int interested;
  final EventStatus status;
  final DateTime? endsAt;
  final bool online;
  final String hostId;
  final String hostAvatarAsset;
  final bool hostIsDesigner;
  final bool hostFollowed;

  /// The live stream that belongs to the event, when one is open.
  final String? liveId;
  final String shareUrl;

  /// The viewer hosts this event.
  final bool isHost;

  /// `Landmark Centre, Lagos`, or `Online` for an event with no venue.
  String get place {
    if (online && venue.isEmpty) return 'Online';
    if (venue.isEmpty) return city;
    return city.isEmpty ? venue : '$venue, $city';
  }

  Event copyWith({
    Rsvp? rsvp,
    int? going,
    int? interested,
    bool? hostFollowed,
  }) => Event(
    id: id,
    title: title,
    host: host,
    hostName: hostName,
    coverAsset: coverAsset,
    startsAt: startsAt,
    venue: venue,
    city: city,
    going: going ?? this.going,
    fashionWeekId: fashionWeekId,
    rsvp: rsvp ?? this.rsvp,
    description: description,
    interested: interested ?? this.interested,
    status: status,
    endsAt: endsAt,
    online: online,
    hostId: hostId,
    hostAvatarAsset: hostAvatarAsset,
    hostIsDesigner: hostIsDesigner,
    hostFollowed: hostFollowed ?? this.hostFollowed,
    liveId: liveId,
    shareUrl: shareUrl,
    isHost: isHost,
  );
}

/// A fashion week.
@immutable
class FashionWeek {
  const FashionWeek({
    required this.id,
    required this.name,
    required this.city,
    required this.first,
    required this.last,
    required this.coverAsset,
    this.country = '',
  });

  final String id;
  final String name;
  final String city;

  /// Where the week is held, as the organiser names it (`Nigeria`).
  final String country;
  final DateTime first;
  final DateTime last;
  final String coverAsset;
}

/// Where a host's encoder publishes: the ingest address and the stream key,
/// handed out once.
@immutable
class LiveIngest {
  const LiveIngest({required this.url, required this.streamKey});

  final String url;
  final String streamKey;

  /// The full RTMP address a phone publishes to.
  String get publishUrl => '$url/$streamKey';
}

/// What a replay of an ended live is doing: [none] while the recording has
/// not arrived, [ready] once it can be posted, [processing] while the posted
/// replay is made, [published] once it is a Reel.
enum ReplayState { none, ready, processing, published, failed }

/// How a live went, read by its host once it ended (`GET /live/{id}/summary`).
@immutable
class LiveSummary {
  const LiveSummary({
    required this.durationSeconds,
    required this.peak,
    required this.unique,
    required this.comments,
    required this.hearts,
    this.newFollowers = 0,
    this.replay = ReplayState.none,
    this.replayPostId,
    this.cut = false,
  });

  final int durationSeconds;
  final int peak;
  final int unique;
  final int comments;
  final int hearts;

  /// People who followed the host while the live ran.
  final int newFollowers;
  final ReplayState replay;
  final String? replayPostId;

  /// Staff ended the live.
  final bool cut;
}

/// One person on an event's guest list.
@immutable
class EventAttendee {
  const EventAttendee({
    required this.id,
    required this.username,
    required this.displayName,
    required this.avatarAsset,
    required this.going,
    this.isDesigner = false,
    this.following = false,
    this.city = '',
  });

  final String id;
  final String username;
  final String displayName;
  final String avatarAsset;

  /// Going when true, Interested when false.
  final bool going;
  final bool isDesigner;
  final bool following;

  /// Where the person says they live; empty when they did not say.
  final String city;
}
