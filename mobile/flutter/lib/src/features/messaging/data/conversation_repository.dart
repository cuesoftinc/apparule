import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Messaging: the inbox, requests, threads, sending, accepting and
/// declining. Order threads stay in `OrderRepository` and are merged into
/// [inbox] by id, never copied.
abstract class ConversationRepository {
  /// The Primary folder, newest first (direct, group and order rows).
  Future<List<ConversationSummary>> inbox();

  /// The Requests folder.
  Future<List<ConversationSummary>> requests();

  Future<ConversationThread> thread(String id);

  /// Sends optimistically: the returned message is Sending, and moves to
  /// Sent (or Failed on a forced error).
  Future<Message> send(String conversationId, String text);

  /// Retries a Failed message.
  Future<Message> retry(String conversationId, String messageId);

  Future<void> delete(String conversationId);

  /// Accepting moves a request to Primary.
  Future<void> accept(String conversationId);

  /// Declining mutes the sender for 30 days.
  Future<void> decline(String conversationId);

  /// Starts (or reopens) a conversation with [usernames].
  Future<ConversationSummary> create(List<String> usernames);

  /// Unread rows in Primary; the Messages tab shows a dot when above zero.
  Future<int> unreadCount();
}

/// Overridden per entrypoint (di.dart).
final conversationRepositoryProvider = Provider<ConversationRepository>(
  (ref) => throw UnimplementedError(
    'conversationRepositoryProvider is overridden by '
    'fakeRepositoryOverrides',
  ),
);
