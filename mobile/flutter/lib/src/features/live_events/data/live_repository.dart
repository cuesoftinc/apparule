import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Live: who is live, a stream, its chat, going live and ending.
abstract class LiveRepository {
  /// Live and upcoming first, then replays.
  Future<List<LiveStream>> liveNow();

  Future<LiveStream> stream(String id);

  Future<List<LiveComment>> comments(String id);

  Future<LiveComment> sendComment(String id, String text);

  /// Starts a stream by the viewer (designer accounts only).
  Future<LiveStream> goLive({required String title, String? lookPostId});

  /// Ends the viewer's stream; it becomes a replay.
  Future<LiveStream> end(String id);
}

/// Events and fashion weeks.
abstract class EventRepository {
  /// Soonest first; [fashionWeekId] limits to one week.
  Future<List<Event>> events({String? fashionWeekId});

  Future<Event> event(String id);

  Future<Event> rsvp(String id, Rsvp value);

  Future<Event> create({
    required String title,
    required DateTime startsAt,
    required String venue,
    required String city,
  });

  /// Usernames going to an event.
  Future<List<String>> attendees(String id);

  Future<List<FashionWeek>> fashionWeeks();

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
