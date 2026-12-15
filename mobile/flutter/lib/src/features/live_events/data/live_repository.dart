import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Live: who is live, a stream, its chat, going live and ending.
abstract class LiveRepository {
  /// Live and upcoming first, then replays.
  Future<List<LiveStream>> liveNow();

  /// The first page carries the streams live now and upcoming, then every
  /// page of replays.
  Future<PagedPage<LiveStream>> livePage({String? cursor});

  Future<LiveStream> stream(String id);

  Future<List<LiveComment>> comments(String id);

  Future<LiveComment> sendComment(String id, String text);

  /// Opens a stream for the viewer (designer accounts only); its channel
  /// opens at the provider, then [ingest] gives the address to publish to.
  Future<LiveStream> goLive({
    required String title,
    String? lookPostId,
    String? eventId,
    bool allowComments = true,
  });

  /// The address and key to publish to, handed out once; null while the
  /// channel is still opening.
  Future<LiveIngest?> ingest(String id);

  /// Moves a stream whose encoder is connected to live.
  Future<LiveStream> start(String id);

  /// Ends the viewer's stream; it becomes a replay.
  Future<LiveStream> end(String id);

  /// How an ended stream went, for its host.
  Future<LiveSummary> summary(String id);

  /// Adds [count] reactions of [kind] (`heart`, `applause`, `fire`).
  Future<void> react(String id, String kind, {int count = 1});

  /// Posts the recording of an ended stream as a Reel.
  Future<void> publishReplay(String id);

  /// Hides a published replay from viewers, or shows it again.
  Future<void> setReplayHidden(String postId, {required bool hidden});

  /// Deletes a published replay; the recording stays and can be posted again.
  Future<void> deleteReplay(String postId);
}

/// Events and fashion weeks.
abstract class EventRepository {
  /// Soonest first; [fashionWeekId] limits to one week.
  Future<List<Event>> events({String? fashionWeekId});

  Future<PagedPage<Event>> eventsPage({String? fashionWeekId, String? cursor});

  Future<Event> event(String id);

  Future<Event> rsvp(String id, Rsvp value);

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

    /// An online event carries no venue: its venue, city and country are not
    /// sent.
    bool online = false,

    /// The cover photo's media id from [uploadCover]; none keeps the
    /// event without a cover.
    String? coverMediaId,

    /// False keeps the event a draft only its host sees.
    bool publish = true,
  });

  /// The viewer's own events: drafts, published, cancelled and past.
  Future<List<Event>> myEvents();

  Future<PagedPage<Event>> myEventsPage({String? cursor});

  /// Changes a draft or published event (the host only).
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
  });

  /// Moves a draft to published.
  Future<Event> publish(String id);

  /// Cancels a draft or published event; its guests are told.
  Future<Event> cancel(String id);

  /// Deletes a draft.
  Future<void> deleteDraft(String id);

  /// An event's ticket tiers, cheapest first.
  Future<List<TicketTier>> ticketTiers(String eventId);

  Future<TicketTier> createTier(
    String eventId, {
    required String name,
    required int priceMinor,
    required String currency,
    required int quantity,
  });

  Future<TicketTier> updateTier(
    String tierId, {
    required String name,
    required int priceMinor,
    required int quantity,
  });

  /// Deletes a tier; refused once it has sold.
  Future<void> deleteTier(String tierId);

  /// What an event's tickets sold (the host only).
  Future<TicketSales> sales(String eventId);

  /// Starts buying [quantity] tickets of [tierId]. A free
  /// tier answers an order already paid.
  Future<TicketCheckout> checkout(
    String eventId, {
    required String tierId,
    required int quantity,
  });

  /// Settles the order from the provider's own answer; the order stays
  /// pending until the payment is done.
  Future<TicketVerification> verifyPayment(String orderId, {String? reference});

  /// The viewer's tickets, newest first.
  Future<PagedPage<MyTicket>> myTicketsPage({String? cursor});

  /// Invites a designer to an event (the host only).
  Future<EventInvite> inviteDesigner(
    String eventId, {
    required String username,
    String message = '',
  });

  /// The invites a host sent for an event.
  Future<PagedPage<EventInvite>> eventInvitesPage(
    String eventId, {
    String? cursor,
  });

  /// Withdraws a pending invite (the host only).
  Future<void> withdrawInvite(String inviteId);

  /// The invites sent to the viewer, pending first; [state] limits to one.
  Future<PagedPage<EventInvite>> myInvitesPage({
    InviteState? state,
    String? cursor,
  });

  /// Accepts a pending invite: the viewer joins the event's line-up.
  Future<EventInvite> acceptInvite(String inviteId);

  Future<EventInvite> declineInvite(String inviteId);

  /// Uploads an event's cover photo (a device path or a bundled asset)
  /// through the gate and answers its media id for [create].
  Future<String> uploadCover(
    String source, {
    void Function(double fraction)? onProgress,

    /// The safety check is starting after a quiet spell; the photo goes again.
    void Function()? onSafetyCheckStarting,
  });

  /// Usernames going to an event.
  Future<List<String>> attendees(String id);

  /// The guest list a host reads: people going, or interested.
  Future<PagedPage<EventAttendee>> guestsPage(
    String id, {
    required bool going,
    String? cursor,
  });

  /// The event as an iCalendar file's text.
  Future<String> calendar(String id);

  Future<List<FashionWeek>> fashionWeeks();

  Future<PagedPage<FashionWeek>> fashionWeeksPage({String? cursor});

  Future<FashionWeek> fashionWeek(String id);
}

/// Overridden per entrypoint (di.dart).
final liveRepositoryProvider = Provider<LiveRepository>(
  (ref) => throw UnimplementedError(
    'liveRepositoryProvider is overridden by fakeRepositoryOverrides',
  ),
);

/// Overridden per entrypoint (di.dart).
final eventRepositoryProvider = Provider<EventRepository>(
  (ref) => throw UnimplementedError(
    'eventRepositoryProvider is overridden by fakeRepositoryOverrides',
  ),
);
