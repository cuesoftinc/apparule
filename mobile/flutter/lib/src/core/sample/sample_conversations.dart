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
    id: 'conv-nneka',
    kind: SampleConversationKind.direct,
    title: 'Nneka Obi',
    members: <String>['nneka.obi'],
    unread: true,
    messages: <SampleMessage>[
      SampleMessage(
        id: 'm-nneka-1',
        author: 'nneka.obi',
        text: 'Can you make it in ivory, with slightly longer sleeves?',
        minutesAgo: 90,
      ),
      SampleMessage(
        id: 'm-nneka-2',
        author: 'kiki.adeyemi',
        text: 'Yes, I can do ivory with longer sleeves. Ready in five days.',
        minutesAgo: 60,
      ),
      SampleMessage(
        id: 'm-nneka-3',
        author: 'nneka.obi',
        text: 'Love the colour!',
        minutesAgo: 20,
        kind: 'storyReply',
        refId: 'story-own-1',
      ),
      SampleMessage(
        id: 'm-nneka-4',
        author: 'nneka.obi',
        text: 'Can you do it in ivory?',
        minutesAgo: 2,
      ),
    ],
  ),
  SampleConversation(
    id: 'conv-atelier-fans',
    kind: SampleConversationKind.group,
    title: 'Atelier Fans',
    members: <String>['chidi.okafor', 'nneka.obi', 'femi'],
    unread: true,
    messages: <SampleMessage>[
      SampleMessage(
        id: 'm-fans-1',
        author: 'nneka.obi',
        text: 'Who is going to the Abuja fitting?',
        minutesAgo: 80,
      ),
      SampleMessage(
        id: 'm-fans-2',
        author: 'chidi.okafor',
        text: 'I can bring the fabric',
        minutesAgo: 14,
      ),
    ],
  ),
  SampleConversation(
    id: 'conv-order-1042',
    kind: SampleConversationKind.order,
    title: 'Amara Designs',
    members: <String>['amara.designs'],
    orderId: 'req-apr-1042',
    messages: <SampleMessage>[
      SampleMessage(
        id: 'm-1042-1',
        author: 'amara.designs',
        text: 'Quote sent',
        minutesAgo: 600,
        kind: 'orderCard',
        refId: 'req-apr-1042',
      ),
      SampleMessage(
        id: 'm-1042-2',
        author: 'amara.designs',
        text: 'Quote sent, ₦45,000',
        minutesAgo: 60,
      ),
    ],
  ),
  SampleConversation(
    id: 'conv-tunde-bello',
    kind: SampleConversationKind.direct,
    title: 'Tunde Bello',
    members: <String>['tunde.bello'],
    messages: <SampleMessage>[
      SampleMessage(
        id: 'm-tb-1',
        author: 'tunde.bello',
        text: 'Sent a look, Aso Oke Agbada',
        minutesAgo: 180,
        kind: 'sharedLook',
        refId: 'post-ade-aso-oke',
      ),
    ],
  ),
  SampleConversation(
    id: 'conv-order-1058',
    kind: SampleConversationKind.order,
    title: 'Maison Bisi',
    members: <String>['maisonbisi'],
    orderId: 'req-apr-1058',
    messages: <SampleMessage>[
      SampleMessage(
        id: 'm-1058-1',
        author: 'maisonbisi',
        text: 'Delivered, ₦62,000',
        minutesAgo: 1440,
      ),
    ],
  ),
  SampleConversation(
    id: 'conv-fw-crew',
    kind: SampleConversationKind.group,
    title: 'Lagos Fashion Week Crew',
    members: <String>['femi', 'emeka.eze', 'tunde.bello'],
    messages: <SampleMessage>[
      SampleMessage(
        id: 'm-fw-1',
        author: 'femi',
        text: 'Doors open at 6pm',
        minutesAgo: 2880,
      ),
    ],
  ),
  SampleConversation(
    id: 'conv-order-1044',
    kind: SampleConversationKind.order,
    title: 'Tunde Okonkwo',
    members: <String>['tunde.o'],
    orderId: 'req-apr-1044',
    messages: <SampleMessage>[
      SampleMessage(
        id: 'm-1044-1',
        author: 'tunde.o',
        text: 'Shipped, ₦22,000',
        minutesAgo: 4320,
      ),
    ],
  ),
  SampleConversation(
    id: 'conv-request-tolu',
    kind: SampleConversationKind.request,
    title: 'Tolu Adeyemi',
    members: <String>['tolu.adeyemi'],
    unread: true,
    messages: <SampleMessage>[
      SampleMessage(
        id: 'm-tolu-1',
        author: 'tolu.adeyemi',
        text: 'Hello, do you cut for tall frames?',
        minutesAgo: 35,
      ),
    ],
  ),
];
