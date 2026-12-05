import 'package:flutter/foundation.dart';

/// The kind of a conversation (Inbox row).
enum ConversationKind { direct, group, order, request }

/// The kind of a message bubble.
enum MessageKind { text, sharedLook, storyReply, orderCard, deleted, system }

/// Delivery state of a message the viewer sent (MI-18).
enum MessageState { sending, sent, failed, read }

/// One inbox row.
@immutable
class ConversationSummary {
  const ConversationSummary({
    required this.id,
    required this.kind,
    required this.title,
    required this.lastLine,
    required this.lastAt,
    required this.avatarAssets,
    this.unread = false,
    this.orderId,
  });

  final String id;
  final ConversationKind kind;
  final String title;
  final String lastLine;
  final DateTime lastAt;

  /// One avatar (direct), two (group) or the order's look (order).
  final List<String> avatarAssets;
  final bool unread;

  /// Set on an order row: the order the thread lives in. Order threads stay
  /// in `OrderRepository` and are merged into the inbox by this id.
  final String? orderId;
}

/// One message in a thread, oldest first.
@immutable
class Message {
  const Message({
    required this.id,
    required this.author,
    required this.kind,
    required this.at,
    this.text,
    this.refId,
    this.state = MessageState.sent,
    this.mine = false,
  });

  final String id;
  final String author;
  final MessageKind kind;
  final DateTime at;
  final String? text;

  /// The look post, story item or order the message points at.
  final String? refId;
  final MessageState state;
  final bool mine;

  Message copyWith({MessageState? state}) => Message(
    id: id,
    author: author,
    kind: kind,
    at: at,
    text: text,
    refId: refId,
    state: state ?? this.state,
    mine: mine,
  );
}

/// One thread: its summary, members and messages.
@immutable
class ConversationThread {
  const ConversationThread({
    required this.summary,
    required this.members,
    required this.messages,
  });

  final ConversationSummary summary;

  /// Usernames besides the viewer.
  final List<String> members;
  final List<Message> messages;
}
