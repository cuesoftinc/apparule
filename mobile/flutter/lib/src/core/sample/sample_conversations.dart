import 'package:apparule/src/core/sample/sample_clock.dart';

/// The kind of a conversation.
enum SampleConversationKind { direct, group, order, request }

/// One chat message. Order is chronological in a thread.
class SampleMessage {
  const SampleMessage({
    required this.id,
    required this.author,
    required this.text,
    required this.minutesAgo,
    this.kind = 'text',
    this.refId,
  });

  final String id;
  final String author;
  final String text;
  final int minutesAgo;

  /// `text`, `sharedLook`, `storyReply`, `orderCard`, `system`.
  final String kind;

  /// The look post, story item or order the message points at.
  final String? refId;

  DateTime get at => sampleAgo(Duration(minutes: minutesAgo));
}

/// One inbox row and its thread.
class SampleConversation {
  const SampleConversation({
    required this.id,
    required this.kind,
    required this.title,
    required this.members,
    required this.messages,
    this.unread = false,
    this.orderId,
  });

  final String id;
  final SampleConversationKind kind;
  final String title;

  /// Usernames besides the viewer.
  final List<String> members;
  final List<SampleMessage> messages;
  final bool unread;

  /// Set on an order thread: the order it lives in, never copied.
  final String? orderId;

  SampleMessage get last => messages.last;
}

/// The Primary folder, newest first, then the Requests folder. Chat text is
/// unique per thread and request previews equal the thread text.
const List<SampleConversation> sampleConversations = <SampleConversation>[
  SampleConversation(
    id: 'conv-obi',
    kind: SampleConversationKind.direct,
    title: 'Obiageli Nnamdi',
    members: <String>['obi.nnamdi'],
    unread: true,
    messages: <SampleMessage>[
      SampleMessage(
        id: 'm-obi-1',
        author: 'obi.nnamdi',
        text: 'Can you make it in ivory, with slightly longer sleeves?',
        minutesAgo: 90,
      ),
      SampleMessage(
        id: 'm-obi-2',
        author: 'temi.adeyemi',
        text: 'Yes, I can do ivory with longer sleeves. Ready in five days.',
        minutesAgo: 60,
      ),
      SampleMessage(
        id: 'm-obi-3',
        author: 'obi.nnamdi',
        text: 'Love the colour!',
        minutesAgo: 20,
        kind: 'storyReply',
        refId: 'story-own-1',
      ),
      SampleMessage(
        id: 'm-obi-4',
        author: 'obi.nnamdi',
        text: 'Can you do it in ivory?',
        minutesAgo: 2,
      ),
    ],
  ),
  SampleConversation(
    id: 'conv-atelier-fans',
    kind: SampleConversationKind.group,
    title: 'Atelier Fans',
    members: <String>['chinedu.ok', 'obi.nnamdi', 'lerato.dlm'],
    unread: true,
    messages: <SampleMessage>[
      SampleMessage(
        id: 'm-fans-1',
        author: 'obi.nnamdi',
        text: 'Who is going to the Abuja fitting?',
        minutesAgo: 80,
      ),
      SampleMessage(
        id: 'm-fans-2',
        author: 'chinedu.ok',
        text: 'I can bring the fabric',
        minutesAgo: 14,
      ),
    ],
  ),
  SampleConversation(
    id: 'conv-order-1042',
    kind: SampleConversationKind.order,
    title: 'Maison Adaora',
    members: <String>['maisonadaora'],
    orderId: 'req-apr-1042',
    messages: <SampleMessage>[
      SampleMessage(
        id: 'm-1042-1',
        author: 'maisonadaora',
        text: 'Quote sent',
        minutesAgo: 600,
        kind: 'orderCard',
        refId: 'req-apr-1042',
      ),
      SampleMessage(
        id: 'm-1042-2',
        author: 'maisonadaora',
        text: 'Quote sent, ₦45,000',
        minutesAgo: 60,
      ),
    ],
  ),
  SampleConversation(
    id: 'conv-marcus',
    kind: SampleConversationKind.direct,
    title: 'Marcus Bellamy',
    members: <String>['marcus.bellamy'],
    messages: <SampleMessage>[
      SampleMessage(
        id: 'm-tb-1',
        author: 'marcus.bellamy',
        text: 'Sent a look, Aso Oke Agbada',
        minutesAgo: 180,
        kind: 'sharedLook',
        refId: 'post-kemi-lace-asoebi',
      ),
    ],
  ),
  SampleConversation(
    id: 'conv-order-1058',
    kind: SampleConversationKind.order,
    title: 'Yaba Thread Club',
    members: <String>['yabathreadclub'],
    orderId: 'req-apr-1058',
    messages: <SampleMessage>[
      SampleMessage(
        id: 'm-1058-1',
        author: 'yabathreadclub',
        text: 'Delivered, ₦62,000',
        minutesAgo: 1440,
      ),
    ],
  ),
  SampleConversation(
    id: 'conv-fw-crew',
    kind: SampleConversationKind.group,
    title: 'Lagos Fashion Week Crew',
    members: <String>['lerato.dlm', 'brian.otieno', 'marcus.bellamy'],
    messages: <SampleMessage>[
      SampleMessage(
        id: 'm-fw-1',
        author: 'lerato.dlm',
        text: 'Doors open at 6pm',
        minutesAgo: 2880,
      ),
    ],
  ),
  SampleConversation(
    id: 'conv-order-1044',
    kind: SampleConversationKind.order,
    title: 'Iyabo Aso-Oke House',
    members: <String>['iyabo.asooke'],
    orderId: 'req-apr-1044',
    messages: <SampleMessage>[
      SampleMessage(
        id: 'm-1044-1',
        author: 'iyabo.asooke',
        text: 'Shipped, ₦22,000',
        minutesAgo: 4320,
      ),
    ],
  ),
  SampleConversation(
    id: 'conv-request-akosua',
    kind: SampleConversationKind.request,
    title: 'Akosua Boateng',
    members: <String>['akosua.b'],
    unread: true,
    messages: <SampleMessage>[
      SampleMessage(
        id: 'm-akosua-1',
        author: 'akosua.b',
        text: 'Hello, do you cut for tall frames?',
        minutesAgo: 35,
      ),
    ],
  ),
];
