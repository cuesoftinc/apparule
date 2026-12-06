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

  Event copyWith({Rsvp? rsvp, int? going}) => Event(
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
  });

  final String id;
  final String name;
  final String city;
  final DateTime first;
  final DateTime last;
  final String coverAsset;
}
