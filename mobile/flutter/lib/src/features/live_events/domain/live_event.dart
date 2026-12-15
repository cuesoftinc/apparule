import 'package:apparule/src/core/utils/place.dart';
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
    this.authorId = '',
    this.isHost = false,
    this.pressVerified = false,
    this.buyerVerified = false,
  });

  final String id;
  final String author;

  /// The author's account id, for the host to mute; empty where unknown.
  final String authorId;
  final String avatarAsset;
  final String text;
  final DateTime at;
  final bool isHost;
  final bool pressVerified;
  final bool buyerVerified;
}

/// The viewer's answer to an event.
enum Rsvp { notGoing, interested, going }

/// Where an event stands on its day.
enum EventStatus { draft, upcoming, live, ended, cancelled }

/// The time zone an event without one is read in: the one the API stores for
/// an event made with none.
const String eventDefaultTimezone = 'UTC';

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
    this.liveAccess,
    this.replayPostId,
    this.shareUrl = '',
    this.isHost = false,
    this.ticketing,
    this.lineup = const <EventPerson>[],
    this.myInvite,
    this.timezone = eventDefaultTimezone,
    this.country = '',
    this.guestListVisible = false,
    this.canSeeGuestList = false,
    this.pressKitPublished = false,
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

  /// Who may watch [liveId]: free, or ticket holders only; null when the
  /// server did not say.
  final LiveAccess? liveAccess;

  /// The replay of the ended stream this viewer may watch, as a Reel; null
  /// while there is none, or when it is hidden or ticket-only for them.
  final String? replayPostId;
  final String shareUrl;

  /// The viewer hosts this event.
  final bool isHost;

  /// What the event sells; null when it sells no tickets.
  final EventTicketing? ticketing;

  /// The designers who accepted an invite to the event.
  final List<EventPerson> lineup;

  /// The viewer's own invite to the event, when a host invited them.
  final EventInviteRef? myInvite;

  /// The IANA zone the host set.
  final String timezone;

  /// The venue's country, an ISO 3166 code; empty for an online event.
  final String country;

  /// The host shows the guest list to ticket holders.
  final bool guestListVisible;

  /// The viewer reads the guest list: the host, or a ticket holder of an
  /// event that shows it.
  final bool canSeeGuestList;

  /// The event's press kit is published. A viewer who is not the host is
  /// offered it only then: an unpublished kit answers 404 to everyone else.
  final bool pressKitPublished;

  /// The event's stream is for ticket holders only, so a ticket opens it; a
  /// stream whose access the server did not say counts as ticket-only.
  bool get ticketOnlyStream => liveId != null && liveAccess != LiveAccess.free;

  /// `Landmark Centre, Lagos`, or `Online` for an event with no venue.
  String get place {
    if (online && venue.isEmpty) return 'Online';
    return joinPlace(<String>[venue, city]);
  }

  Event copyWith({
    Rsvp? rsvp,
    int? going,
    int? interested,
    bool? hostFollowed,
    EventInviteRef? myInvite,
    bool clearInvite = false,
    List<EventPerson>? lineup,
    EventStatus? status,
    EventTicketing? ticketing,
    bool clearTicketing = false,
    bool? canSeeGuestList,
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
    status: status ?? this.status,
    endsAt: endsAt,
    online: online,
    hostId: hostId,
    hostAvatarAsset: hostAvatarAsset,
    hostIsDesigner: hostIsDesigner,
    hostFollowed: hostFollowed ?? this.hostFollowed,
    liveId: liveId,
    liveAccess: liveAccess,
    replayPostId: replayPostId,
    shareUrl: shareUrl,
    isHost: isHost,
    ticketing: clearTicketing ? null : ticketing ?? this.ticketing,
    lineup: lineup ?? this.lineup,
    myInvite: clearInvite ? null : myInvite ?? this.myInvite,
    timezone: timezone,
    country: country,
    guestListVisible: guestListVisible,
    canSeeGuestList: canSeeGuestList ?? this.canSeeGuestList,
    pressKitPublished: pressKitPublished,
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
    this.pictures = const <FashionWeekPicture>[],
  });

  final String id;
  final String name;
  final String city;

  /// Where the week is held, as the organiser names it (`Nigeria`).
  final String country;
  final DateTime first;
  final DateTime last;
  final String coverAsset;

  /// The strip under the week's caption (R55), in strip order; only the
  /// filled slots, and only on the week's own page.
  final List<FashionWeekPicture> pictures;
}

/// The four slots of a week's picture strip, in strip order.
enum FashionWeekPictureKind { runway, frontRow, pit, backstage }

/// One picture of a week's strip: its slot and where to load it.
@immutable
class FashionWeekPicture {
  const FashionWeekPicture({required this.kind, required this.url});

  final FashionWeekPictureKind kind;
  final String url;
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
    this.replayHidden = false,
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

  /// The host hid the published replay from viewers.
  final bool replayHidden;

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

/// A person as an event names them: its host, a line-up member or an invitee.
@immutable
class EventPerson {
  const EventPerson({
    required this.id,
    required this.username,
    required this.displayName,
    this.avatarAsset = '',
    this.isDesigner = false,
  });

  final String id;
  final String username;
  final String displayName;
  final String avatarAsset;
  final bool isDesigner;
}

/// What an event sells: the cheapest tier's price and whether every tier is
/// gone (`ticketing` on an event payload).
@immutable
class EventTicketing {
  const EventTicketing({
    required this.fromMinor,
    required this.currency,
    this.soldOut = false,
    this.hasTiers = true,
  });

  final int fromMinor;
  final String currency;
  final bool soldOut;
  final bool hasTiers;

  bool get isFree => fromMinor == 0;
}

/// Where an invite stands.
enum InviteState { pending, accepted, declined, withdrawn }

/// The viewer's own invite to an event (`my_invite` on an event payload).
@immutable
class EventInviteRef {
  const EventInviteRef({required this.id, required this.state});

  final String id;
  final InviteState state;
}

/// An event as another record names it: an invite or a ticket.
@immutable
class EventSummary {
  const EventSummary({
    required this.id,
    required this.title,
    required this.startsAt,
    this.endsAt,
    this.coverAsset = '',
    this.venue = '',
    this.city = '',
    this.host,
  });

  final String id;
  final String title;
  final DateTime startsAt;

  /// When it ends; null from a server that did not say.
  final DateTime? endsAt;
  final String coverAsset;
  final String venue;
  final String city;
  final EventPerson? host;

  String get place => joinPlace(<String>[venue, city]);
}

/// An invite of a designer to an event: the host reads it with its
/// [invitee], the invitee reads it with its [event].
@immutable
class EventInvite {
  const EventInvite({
    required this.id,
    required this.state,
    this.message = '',
    this.createdAt,
    this.invitee,
    this.event,
  });

  final String id;
  final InviteState state;
  final String message;
  final DateTime? createdAt;
  final EventPerson? invitee;
  final EventSummary? event;

  EventInvite withState(InviteState state) => EventInvite(
    id: id,
    state: state,
    message: message,
    createdAt: createdAt,
    invitee: invitee,
    event: event,
  );
}

/// One ticket tier of an event.
@immutable
class TicketTier {
  const TicketTier({
    required this.id,
    required this.eventId,
    required this.name,
    required this.priceMinor,
    required this.currency,
    required this.quantity,
    this.sold = 0,
    int? remaining,
  }) : remaining = remaining ?? quantity - sold;

  final String id;
  final String eventId;
  final String name;
  final int priceMinor;
  final String currency;
  final int quantity;
  final int sold;
  final int remaining;

  bool get isFree => priceMinor == 0;
  bool get soldOut => remaining <= 0;

  /// A tier with a sale is kept: the host cannot delete it.
  bool get hasSales => sold > 0;
}

/// Where a ticket order stands.
enum TicketOrderStatus { pending, paid, failed, refunded }

/// One purchase of tickets of one tier.
@immutable
class TicketOrder {
  const TicketOrder({
    required this.id,
    required this.status,
    required this.quantity,
    required this.amountMinor,
    required this.currency,
    this.reference = '',
    this.tier,
  });

  final String id;
  final TicketOrderStatus status;
  final int quantity;
  final int amountMinor;
  final String currency;
  final String reference;
  final TicketTier? tier;
}

/// What starting a purchase answers: the order and, for a priced tier, the
/// provider's hosted page (Paystack or Stripe).
@immutable
class TicketCheckout {
  const TicketCheckout({
    required this.order,
    this.provider = '',
    this.url,
    this.tickets = const <Ticket>[],
  });

  final TicketOrder order;
  final String provider;
  final String? url;

  /// The tickets a free tier made at once; empty for a priced tier.
  final List<Ticket> tickets;

  /// A free tier is paid at once and has no page to open.
  bool get settled => order.status == TicketOrderStatus.paid;
}

/// One ticket and its entry code.
@immutable
class Ticket {
  const Ticket({required this.id, required this.code});

  final String id;
  final String code;
}

/// A verified purchase: its order and the tickets it made once paid.
@immutable
class TicketVerification {
  const TicketVerification({
    required this.order,
    this.tickets = const <Ticket>[],
  });

  final TicketOrder order;
  final List<Ticket> tickets;
}

/// One of the viewer's tickets with its order and event.
@immutable
class MyTicket {
  const MyTicket({
    required this.ticket,
    required this.order,
    required this.event,
  });

  final Ticket ticket;
  final TicketOrder order;
  final EventSummary event;
}

/// What one tier sold.
@immutable
class TierSales {
  const TierSales({
    required this.tierId,
    required this.name,
    required this.sold,
    required this.grossMinor,
  });

  final String tierId;
  final String name;
  final int sold;
  final int grossMinor;
}

/// What an event's tickets sold, for its host.
@immutable
class TicketSales {
  const TicketSales({
    required this.sold,
    required this.grossMinor,
    required this.currency,
    this.byTier = const <TierSales>[],
  });

  final int sold;
  final int grossMinor;
  final String currency;
  final List<TierSales> byTier;
}
