import 'package:apparule/src/core/sample/sample_world.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';

/// The TEST_MODE messaging fake over the sample world.
class ConversationRepositoryFake implements ConversationRepository {
  ConversationRepositoryFake({this.viewer = 'temi.adeyemi'}) {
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
    return ConversationSummary(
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
  Future<List<ConversationSummary>> inbox() async =>
      _sortedSummaries(_primaryIds);

  @override
  Future<List<ConversationSummary>> requests() async =>
      _sortedSummaries(_requestIds);

  @override
  Future<ConversationThread> thread(String id) async {
    _unread.remove(id);
    return ConversationThread(
      summary: _summary(id),
      members: _meta[id]!.members,
      messages: List<Message>.unmodifiable(_threads[id]!),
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
  Future<int> unreadCount() async => _primaryIds.where(_unread.contains).length;
}
