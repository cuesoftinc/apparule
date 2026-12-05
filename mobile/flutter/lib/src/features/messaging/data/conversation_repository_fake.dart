import 'package:apparule/src/core/sample/sample_world.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';

/// The TEST_MODE messaging fake over the sample world.
class ConversationRepositoryFake implements ConversationRepository {
  ConversationRepositoryFake({
    this.viewer = 'temi.adeyemi',
    this.states = false,
  }) {
    for (final c in sampleConversations) {
      _threads[c.id] = <Message>[
        for (final m in c.messages)
          Message(
            id: m.id,
            author: m.author,
            kind: switch (m.kind) {
              'sharedLook' => MessageKind.sharedLook,
              'storyReply' => MessageKind.storyReply,
              'orderCard' => MessageKind.orderCard,
              'system' => MessageKind.system,
              _ => MessageKind.text,
            },
            at: m.at,
            text: m.text,
            refId: m.refId,
            mine: m.author == viewer,
          ),
      ];
      _meta[c.id] = c;
      if (c.kind == SampleConversationKind.request) {
        _requestIds.add(c.id);
      } else {
        _primaryIds.add(c.id);
      }
      if (c.unread) _unread.add(c.id);
    }
  }

  final String viewer;

  /// Phone pictures of the Loading, Error, Empty and No Access states: the
  /// inbox answers after a long wait, Requests fails once then answers
  /// empty, the first thread and New Message list fail once and then wait
  /// before answering, and the Atelier Fans group has removed the viewer.
  final bool states;
  static const Duration _stateWait = Duration(seconds: 40);
  int _requestCalls = 0;
  int _threadCalls = 0;
  int _peopleCalls = 0;
  final Map<String, List<Message>> _threads = <String, List<Message>>{};
  final Map<String, SampleConversation> _meta = <String, SampleConversation>{};
  final List<String> _primaryIds = <String>[];
  final List<String> _requestIds = <String>[];
  final Set<String> _unread = <String>{};

  /// Ids whose next send fails (the Retry state).
  final Set<String> failNextSendIn = <String>{};

  ConversationSummary _summary(String id) {
    final c = _meta[id]!;
    final messages = _threads[id]!;
    final last = messages.last;
    final kind = switch (c.kind) {
      SampleConversationKind.direct => ConversationKind.direct,
      SampleConversationKind.group => ConversationKind.group,
      SampleConversationKind.order => ConversationKind.order,
      SampleConversationKind.request => ConversationKind.request,
    };
    final order = c.orderId == null
        ? null
        : sampleOrders.firstWhere((o) => o.id == c.orderId);
    final quote = order?.quote;
    return ConversationSummary(
      lastAuthor: c.kind == SampleConversationKind.group
          ? sampleOf(last.author).displayName.split(' ').first
          : null,
      orderLine: order == null
          ? null
          : quote == null
          ? _orderStatusLabel(order.status)
          : '${_orderStatusLabel(order.status)} · ${quote.text}',
      id: id,
      kind: kind,
      title: c.title,
      lastLine: last.text ?? '',
      lastAt: last.at,
      orderId: c.orderId,
      unread: _unread.contains(id),
      avatarAssets: order != null
          ? <String>[sampleLookAsset(order.still)]
          : <String>[for (final m in c.members.take(2)) sampleAvatarAsset(m)],
    );
  }

  List<ConversationSummary> _sortedSummaries(List<String> ids) =>
      <ConversationSummary>[for (final id in ids) _summary(id)]
        ..sort((a, b) => b.lastAt.compareTo(a.lastAt));

  @override
  Future<List<ConversationSummary>> inbox() async {
    if (states) await Future<void>.delayed(_stateWait);
    return _sortedSummaries(_primaryIds);
  }

  @override
  Future<List<ConversationSummary>> requests() async {
    if (states && _requestCalls++ == 0) {
      throw StateError('Requests unavailable');
    }
    return states
        ? const <ConversationSummary>[]
        : _sortedSummaries(_requestIds);
  }

  @override
  Future<ConversationThread> thread(String id) async {
    if (states) {
      final call = _threadCalls++;
      if (call == 0) throw StateError('Thread unavailable');
      if (call == 1) await Future<void>.delayed(_stateWait);
    }
    _unread.remove(id);
    return ConversationThread(
      canSend: !(states && id == 'conv-atelier-fans'),
      summary: _summary(id),
      members: _meta[id]!.members,
      messages: List<Message>.unmodifiable(_threads[id]!),
      memberAvatars: <String, String>{
        for (final u in <String>[viewer, ..._meta[id]!.members])
          u: sampleAvatarAsset(u),
      },
      memberCities: <String, String>{
        for (final u in <String>[viewer, ..._meta[id]!.members])
          u: sampleOf(u).city,
      },
      memberNames: <String, String>{
        for (final u in <String>[viewer, ..._meta[id]!.members])
          u: sampleOf(u).displayName,
      },
    );
  }

  @override
  Future<Message> send(String conversationId, String text) async {
    final list = _threads[conversationId]!;
    final failed = failNextSendIn.remove(conversationId);
    final message = Message(
      id: '$conversationId-m${list.length + 1}',
      author: viewer,
      kind: MessageKind.text,
      at: sampleNow,
      text: text,
      mine: true,
      state: failed ? MessageState.failed : MessageState.sent,
    );
    list.add(message);
    return message;
  }

  @override
  Future<Message> retry(String conversationId, String messageId) async {
    final list = _threads[conversationId]!;
    final i = list.indexWhere((m) => m.id == messageId);
    return list[i] = list[i].copyWith(state: MessageState.sent);
  }

  @override
  Future<void> delete(String conversationId) async {
    _primaryIds.remove(conversationId);
    _requestIds.remove(conversationId);
  }

  @override
  Future<void> react(
    String conversationId,
    String messageId,
    String emoji,
  ) async {
    final list = _threads[conversationId]!;
    final i = list.indexWhere((m) => m.id == messageId);
    final same = list[i].reaction == emoji;
    list[i] = list[i].copyWith(
      reaction: same ? null : emoji,
      clearReaction: same,
    );
  }

  @override
  Future<void> deleteMessage(String conversationId, String messageId) async {
    final list = _threads[conversationId]!;
    final i = list.indexWhere((m) => m.id == messageId);
    list[i] = list[i].copyWith(kind: MessageKind.deleted);
  }

  @override
  Future<void> accept(String conversationId) async {
    if (_requestIds.remove(conversationId)) _primaryIds.add(conversationId);
  }

  @override
  Future<void> decline(String conversationId) async {
    _requestIds.remove(conversationId);
  }

  @override
  Future<ConversationSummary> create(List<String> usernames) async {
    if (usernames.length == 1) {
      for (final id in _primaryIds) {
        final c = _meta[id]!;
        if (c.kind == SampleConversationKind.direct &&
            c.members.length == 1 &&
            c.members.first == usernames.first) {
          return _summary(id);
        }
      }
    }
    final id = 'conv-new-${_meta.length + 1}';
    _meta[id] = SampleConversation(
      id: id,
      kind: usernames.length > 1
          ? SampleConversationKind.group
          : SampleConversationKind.direct,
      title: usernames.map((u) => sampleOf(u).displayName).join(', '),
      members: usernames,
      messages: const <SampleMessage>[],
    );
    _threads[id] = <Message>[
      Message(
        id: '$id-m0',
        author: viewer,
        kind: MessageKind.system,
        at: sampleNow,
        text: 'You started this conversation',
      ),
    ];
    _primaryIds.add(id);
    return _summary(id);
  }

  @override
  Future<List<MessagePerson>> people(String query) async {
    if (states) {
      final call = _peopleCalls++;
      if (call == 0) throw StateError('People unavailable');
      if (call == 1) await Future<void>.delayed(_stateWait);
    }
    final needle = query.trim().toLowerCase();
    return <MessagePerson>[
      for (final p in samplePeople)
        if (p.username != viewer &&
            (needle.isEmpty ||
                p.displayName.toLowerCase().contains(needle) ||
                p.username.toLowerCase().contains(needle)))
          MessagePerson(
            username: p.username,
            displayName: p.displayName,
            city: p.city,
            avatarAsset: p.avatarAsset,
            isDesigner: p.isDesigner,
          ),
    ];
  }

  @override
  Future<int> unreadCount() async => _primaryIds.where(_unread.contains).length;
}

/// The sentence-case status in an order row's preview.
String _orderStatusLabel(String status) => switch (status) {
  'in_progress' => 'In progress',
  'requested' => 'Requested',
  'quoted' => 'Quote sent',
  _ => '${status[0].toUpperCase()}${status.substring(1).replaceAll('_', ' ')}',
};
