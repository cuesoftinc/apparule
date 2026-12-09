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
  ///
  /// [replyToId] quotes that message of the same chat.
  Future<Message> send(
    String conversationId,
    String text, {
    String? replyToId,
  });

  /// Sends the photos at [paths] (device files or bundled samples) as one
  /// message with an optional caption; throws when an upload or the send
  /// fails, and a refused photo throws its refusal.
  Future<Message> sendPhotos(
    String conversationId,
    List<String> paths, {
    String? text,
    String? replyToId,
  });

  /// Sends the look [postId] as a card in the chat [conversationId] (C80);
  /// throws when the send fails.
  Future<Message> sendPost(String conversationId, String postId);

  /// Retries a Failed message.
  Future<Message> retry(String conversationId, String messageId);

  Future<void> delete(String conversationId);

  /// Leaves [emoji] as the viewer's reaction on a message (the same emoji
  /// again removes it).
  Future<void> react(String conversationId, String messageId, String emoji);

  /// Deletes a message the viewer sent, for everyone: it stays as Deleted.
  Future<void> deleteMessage(String conversationId, String messageId);

  /// Accepting moves a request to Primary.
  Future<void> accept(String conversationId);

  /// Declining mutes the sender for 30 days.
  Future<void> decline(String conversationId);

  /// Starts (or reopens) a conversation with [usernames]; two or more make
  /// a group named [title].
  Future<ConversationSummary> create(List<String> usernames, {String? title});

  /// The group behind Group Info; a NoAccessError when the viewer was
  /// removed from it.
  Future<GroupInfo> group(String id);

  /// Mutes or unmutes the group's notifications for the viewer.
  Future<void> setMuted(String id, {required bool muted});

  /// The viewer leaves the group.
  Future<void> leave(String id);

  /// The owner adds [usernames] to the group.
  Future<void> addMembers(String id, List<String> usernames);

  /// The owner removes one member.
  Future<void> removeMember(String id, String username);

  /// The people the viewer can start a conversation with, matching [query]
  /// on name or username (all of them when empty).
  Future<List<MessagePerson>> people(String query);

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
