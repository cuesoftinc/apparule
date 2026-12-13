import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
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
      _members[c.id] = <String>[...c.members];
      _titles[c.id] = c.title;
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
  final Map<String, List<String>> _members = <String, List<String>>{};
  final Map<String, String> _titles = <String, String>{};
  final Set<String> _muted = <String>{};
  final Set<String> _left = <String>{};
  final Set<String> _owned = <String>{};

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
      SampleConversationKind.request =>
        _requestIds.contains(id)
            ? ConversationKind.request
            : ConversationKind.direct,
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
      title: _titles[id] ?? c.title,
      lastLine: last.text ?? '',
      lastAt: last.at,
      orderId: c.orderId,
      unread: _unread.contains(id),
      avatarAssets: order != null
          ? <String>[sampleLookAsset(order.still)]
          : <String>[
              for (final m in _members[id]!.take(2)) sampleAvatarAsset(m),
            ],
    );
  }

  List<ConversationSummary> _sortedSummaries(List<String> ids) =>
      <ConversationSummary>[for (final id in ids) _summary(id)]
        ..sort((a, b) => b.lastAt.compareTo(a.lastAt));

  @override
  Future<PagedPage<ConversationSummary>> inboxPage({String? cursor}) async {
    if (states && cursor == null) await Future<void>.delayed(_stateWait);
    return pageOfList(_sortedSummaries(_primaryIds), cursor);
  }

  @override
  Future<PagedPage<ConversationSummary>> requestsPage({String? cursor}) async {
    if (states && cursor == null && _requestCalls++ == 0) {
      throw StateError('Requests unavailable');
    }
    return pageOfList(
      states ? const <ConversationSummary>[] : _sortedSummaries(_requestIds),
      cursor,
    );
  }

  @override
  Future<ConversationThread> thread(String id) async {
    if (states) {
      final call = _threadCalls++;
      if (call == 0) throw StateError('Thread unavailable');
      if (call == 1) await Future<void>.delayed(_stateWait);
    }
    return ConversationThread(
      canSend: !_removed(id),
      summary: _summary(id),
      members: _members[id]!,
      memberAvatars: <String, String>{
        for (final u in <String>[viewer, ..._members[id]!])
          u: sampleAvatarAsset(u),
      },
      memberCities: <String, String>{
        for (final u in <String>[viewer, ..._members[id]!]) u: sampleOf(u).city,
      },
      memberNames: <String, String>{
        for (final u in <String>[viewer, ..._members[id]!])
          u: sampleOf(u).displayName,
      },
    );
  }

  @override
  Future<PagedPage<Message>> messagesPage(
    String conversationId, {
    String? cursor,
  }) async {
    if (cursor == null) _unread.remove(conversationId);
    return pageOfList(_threads[conversationId]!.reversed.toList(), cursor);
  }

  @override
  Future<Message> send(
    String conversationId,
    String text, {
    String? replyToId,
  }) async {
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
      quote: _quote(list, replyToId),
    );
    list.add(message);
    return message;
  }

  @override
  Future<Message> sendPhotos(
    String conversationId,
    List<String> paths, {
    String? text,
    String? replyToId,
  }) async {
    final list = _threads[conversationId]!;
    if (failNextSendIn.remove(conversationId)) {
      throw StateError('Send failed');
    }
    final caption = text?.trim() ?? '';
    final message = Message(
      id: '$conversationId-m${list.length + 1}',
      author: viewer,
      kind: MessageKind.photo,
      at: sampleNow,
      text: caption.isEmpty ? null : caption,
      mine: true,
      photos: List<String>.of(paths),
      quote: _quote(list, replyToId),
    );
    list.add(message);
    return message;
  }

  /// The quote on the newest message of [conversationId], for tests.
  MessageQuote? sentQuoteFor(String conversationId) =>
      _threads[conversationId]?.lastOrNull?.quote;

  MessageQuote? _quote(List<Message> list, String? id) {
    if (id == null) return null;
    final original = list.where((m) => m.id == id).firstOrNull;
    if (original == null) return null;
    return MessageQuote(
      id: original.id,
      author: sampleOf(original.author).displayName,
      preview: original.kind == MessageKind.deleted
          ? ''
          : original.kind == MessageKind.photo && original.text == null
          ? 'Photo'
          : original.text ?? '',
      deleted: original.kind == MessageKind.deleted,
    );
  }

  @override
  Future<Message> sendPost(String conversationId, String postId) async {
    final list = _threads[conversationId]!;
    if (failNextSendIn.remove(conversationId)) {
      throw StateError('Send failed');
    }
    final message = Message(
      id: '$conversationId-m${list.length + 1}',
      author: viewer,
      kind: MessageKind.sharedLook,
      at: sampleNow,
      refId: postId,
      mine: true,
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

  bool _removed(String id) =>
      _left.contains(id) || (states && id == 'conv-atelier-fans');

  @override
  Future<ConversationSummary> create(
    List<String> usernames, {
    String? title,
  }) async {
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
    final named = title?.trim();
    final group = usernames.length > 1;
    _meta[id] = SampleConversation(
      id: id,
      kind: group
          ? SampleConversationKind.group
          : SampleConversationKind.direct,
      title: usernames.map((u) => sampleOf(u).displayName).join(', '),
      members: usernames,
      messages: const <SampleMessage>[],
    );
    _members[id] = <String>[...usernames];
    _titles[id] = group && named != null && named.isNotEmpty
        ? named
        : _meta[id]!.title;
    if (group) _owned.add(id);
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
  Future<GroupInfo> group(String id) async {
    if (_removed(id)) throw NoAccessError('Removed from this group');
    final usernames = _members[id]!;
    final ownerIsViewer = _owned.contains(id);
    final owner = ownerIsViewer ? viewer : usernames.first;
    return GroupInfo(
      id: id,
      title: _titles[id]!,
      avatarAssets: <String>[
        for (final u in usernames.take(2)) sampleAvatarAsset(u),
      ],
      memberCount: usernames.length + 1,
      createdBy: sampleOf(owner).displayName,
      viewerIsOwner: ownerIsViewer,
      muted: _muted.contains(id),
      members: <GroupMember>[
        for (final u in usernames)
          GroupMember(
            username: u,
            displayName: sampleOf(u).displayName,
            avatarAsset: sampleAvatarAsset(u),
            role: !ownerIsViewer && u == owner
                ? GroupRole.owner
                : GroupRole.member,
          ),
      ],
    );
  }

  @override
  Future<void> setMuted(String id, {required bool muted}) async {
    if (muted) {
      _muted.add(id);
    } else {
      _muted.remove(id);
    }
  }

  @override
  Future<void> leave(String id) async {
    _primaryIds.remove(id);
    _left.add(id);
  }

  @override
  Future<void> addMembers(String id, List<String> usernames) async {
    for (final u in usernames) {
      if (!_members[id]!.contains(u)) _members[id]!.add(u);
    }
  }

  @override
  Future<void> removeMember(String id, String username) async {
    _members[id]!.remove(username);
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
