import 'package:flutter/foundation.dart';

/// The kind of a conversation (Inbox row).
enum ConversationKind { direct, group, order, request }

/// The kind of a message bubble.
enum MessageKind {
  text,
  photo,
  sharedLook,
  storyReply,
  orderCard,
  deleted,
  system,
}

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
    this.lastAuthor,
    this.orderLine,
  });

  final String id;
  final ConversationKind kind;
  final String title;
  final String lastLine;

  /// First name of the last sender, set on a group row (`Chinedu: …`).
  final String? lastAuthor;

  /// The preview of an order row, `In progress · ₦45,000`.
  final String? orderLine;
  final DateTime lastAt;

  /// One avatar (direct), two (group) or the order's look (order).
  final List<String> avatarAssets;
  final bool unread;

  /// Set on an order row: the order the thread lives in. Order threads stay
  /// in `OrderRepository` and are merged into the inbox by this id.
  final String? orderId;
}

/// The message a reply answers: who wrote it and the first words (or Photo).
@immutable
class MessageQuote {
  const MessageQuote({
    required this.id,
    required this.author,
    required this.preview,
    this.deleted = false,
  });

  final String id;

  /// Display name of the quoted message's sender.
  final String author;
  final String preview;
  final bool deleted;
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
    this.reaction,
    this.photos = const <String>[],
    this.quote,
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

  /// The quick reaction the viewer left on it.
  final String? reaction;

  /// A photo message's pictures in order: signed URLs, or device paths while
  /// the message is sending.
  final List<String> photos;

  /// The message this one answers.
  final MessageQuote? quote;

  Message copyWith({
    MessageState? state,
    MessageKind? kind,
    String? reaction,
    bool clearReaction = false,
  }) => Message(
    id: id,
    author: author,
    kind: kind ?? this.kind,
    at: at,
    text: kind == MessageKind.deleted ? null : text,
    refId: kind == MessageKind.deleted ? null : refId,
    photos: kind == MessageKind.deleted ? const <String>[] : photos,
    quote: kind == MessageKind.deleted ? null : quote,
    state: state ?? this.state,
    mine: mine,
    reaction: clearReaction || kind == MessageKind.deleted
        ? null
        : reaction ?? this.reaction,
  );
}

/// One thread: its summary, members and messages.
@immutable
class ConversationThread {
  const ConversationThread({
    required this.summary,
    required this.members,
    required this.messages,
    this.canSend = true,
    this.requestSent = false,
    this.memberAvatars = const <String, String>{},
    this.memberNames = const <String, String>{},
    this.memberCities = const <String, String>{},
  });

  final ConversationSummary summary;

  /// The viewer started this conversation with someone who has not accepted
  /// yet (Figma Chat Request Sent).
  final bool requestSent;

  /// Avatar asset and display name by username, for every member and the
  /// viewer.
  final Map<String, String> memberAvatars;
  final Map<String, String> memberNames;
  final Map<String, String> memberCities;

  /// False once the viewer was removed from a group or cannot message the
  /// account; the composer is drawn disabled.
  final bool canSend;

  /// Usernames besides the viewer.
  final List<String> members;
  final List<Message> messages;

  /// This thread with [change] applied to the message [id].
  ConversationThread withMessage(String id, Message Function(Message) change) =>
      ConversationThread(
        summary: summary,
        members: members,
        messages: <Message>[
          for (final m in messages) m.id == id ? change(m) : m,
        ],
        canSend: canSend,
        requestSent: requestSent,
        memberAvatars: memberAvatars,
        memberNames: memberNames,
        memberCities: memberCities,
      );
}

/// One person the New Message screen offers.
@immutable
class MessagePerson {
  const MessagePerson({
    required this.username,
    required this.displayName,
    required this.city,
    required this.avatarAsset,
    this.isDesigner = false,
  });

  final String username;
  final String displayName;
  final String city;
  final String avatarAsset;
  final bool isDesigner;
}

/// A member's role in a group.
enum GroupRole { owner, member }

/// One member the Group Info screen lists.
@immutable
class GroupMember {
  const GroupMember({
    required this.username,
    required this.displayName,
    required this.avatarAsset,
    this.role = GroupRole.member,
  });

  final String username;
  final String displayName;
  final String avatarAsset;
  final GroupRole role;
}

/// A group as the Group Info screen shows it: the name, the stacked
/// avatars, the member count and who made it, the viewer's mute and the
/// members besides the viewer.
@immutable
class GroupInfo {
  const GroupInfo({
    required this.id,
    required this.title,
    required this.avatarAssets,
    required this.memberCount,
    required this.createdBy,
    required this.members,
    required this.viewerIsOwner,
    this.muted = false,
  });

  final String id;
  final String title;
  final List<String> avatarAssets;

  /// Every member, the viewer included.
  final int memberCount;

  /// Display name of the group's owner.
  final String createdBy;

  /// Members besides the viewer, the owner first.
  final List<GroupMember> members;
  final bool viewerIsOwner;
  final bool muted;
}
