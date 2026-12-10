import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';

/// One inbox row as the domain summary. [requests] marks the Requests
/// folder; a group row's last author comes from the participants.
ConversationSummary summaryFromInbox(
  Map<String, dynamic> json, {
  required bool requests,
}) {
  final kind = switch (json['kind']) {
    'order' => ConversationKind.order,
    'group' => ConversationKind.group,
    _ => requests ? ConversationKind.request : ConversationKind.direct,
  };
  final last = mapOf(json['last_message']);
  final order = mapOf(json['order']);
  final participants = <AccountRef>[
    for (final p in listOf(json['participants'])) AccountRef.fromJson(p),
  ];
  final senderId = last['sender_id'] as String?;
  final sender = participants.where((p) => p.id == senderId).firstOrNull;
  final price = mapOf(order['price']);
  final status = order['status_label'] as String? ?? order['status'] as String?;
  final avatar = json['avatar_url'] as String?;
  return ConversationSummary(
    id: json['id'] as String,
    kind: kind,
    title: json['title'] as String? ?? '',
    lastLine: last['preview'] as String? ?? '',
    lastAt: last['at'] == null ? DateTime.utc(1970) : timeOf(last['at']),
    avatarAssets: kind == ConversationKind.order
        ? <String>[
            if (order['thumb_url'] is String) order['thumb_url'] as String,
          ]
        : avatar != null && kind != ConversationKind.group
        ? <String>[avatar]
        : <String>[
            for (final p in participants.take(2))
              if (p.avatarUrl != null) p.avatarUrl!,
          ],
    unread: (json['unread'] as num? ?? 0) > 0,
    orderId: kind == ConversationKind.order ? json['id'] as String : null,
    lastAuthor: kind == ConversationKind.group && sender != null
        ? sender.displayName.split(' ').first
        : null,
    orderLine: status == null
        ? null
        : price.isEmpty
        ? status
        : '$status · ${_price(price)}',
  );
}

/// One message payload as the domain message; [viewerId] marks the person's
/// own. A photo message carries its pictures in order; a reply its quote.
Message messageFromJson(Map<String, dynamic> json, {required String viewerId}) {
  final sender = mapOf(json['sender']);
  final shared = mapOf(json['shared_ref']);
  final deleted = json['deleted'] == true;
  final kind = deleted
      ? MessageKind.deleted
      : switch (json['kind']) {
          'story_reply' => MessageKind.storyReply,
          'shared_post' ||
          'shared_reel' ||
          'shared_story' => MessageKind.sharedLook,
          'system' => MessageKind.system,
          'image' => MessageKind.photo,
          _ => MessageKind.text,
        };
  final attachments = <String>[
    for (final a in listOf(json['attachments']))
      if (a['url'] is String) a['url'] as String,
  ];
  final quote = mapOf(json['reply_to']);
  final quoteSender = mapOf(quote['sender']);
  return Message(
    photos: kind == MessageKind.photo
        ? attachments.isNotEmpty
              ? attachments
              : <String>[?json['image_url'] as String?]
        : const <String>[],
    quote: quote.isEmpty
        ? null
        : MessageQuote(
            id: quote['id'] as String,
            author:
                quoteSender['display_name'] as String? ??
                quoteSender['username'] as String? ??
                '',
            preview: quote['preview'] as String? ?? '',
            deleted: quote['deleted'] == true,
          ),
    id: json['id'] as String,
    author: sender['username'] as String? ?? '',
    kind: kind,
    at: timeOf(json['created_at']),
    text: json['body'] as String? ?? json['reaction'] as String?,
    refId: shared['id'] as String?,
    mine: sender['id'] == viewerId,
    reaction: deleted ? null : json['my_reaction'] as String?,
  );
}

/// One order-thread message as the domain message: text and/or photos in
/// order, and the quote when it replies. [me] marks the person's own.
Message threadMessageFromJson(
  Map<String, dynamic> json, {
  required AccountRef me,
}) {
  final photos = <String>[
    for (final a in listOf(json['attachments']))
      if (a['url'] is String) a['url'] as String,
  ];
  if (photos.isEmpty && json['image_url'] is String) {
    photos.add(json['image_url'] as String);
  }
  final quote = mapOf(json['reply_to']);
  final quoteSender = mapOf(quote['sender']);
  final body = json['body'] as String? ?? '';
  final mine = json['author_id'] == me.id;
  return Message(
    id: json['id'] as String,
    author: mine ? me.username : json['author_id'] as String,
    kind: photos.isEmpty ? MessageKind.text : MessageKind.photo,
    at: timeOf(json['created_at']),
    text: photos.isNotEmpty && body.isEmpty ? null : body,
    photos: photos,
    quote: quote.isEmpty
        ? null
        : MessageQuote(
            id: quote['id'] as String,
            author:
                quoteSender['display_name'] as String? ??
                quoteSender['username'] as String? ??
                '',
            preview: quote['preview'] as String? ?? '',
            deleted: quote['deleted'] == true,
          ),
    mine: mine,
  );
}

String _price(Map<String, dynamic> price) => formatMoney(
  (price['amount_minor']! as num).toInt(),
  currency: price['currency']! as String,
);
