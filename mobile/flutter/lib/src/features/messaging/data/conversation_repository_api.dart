import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/api_json.dart';
import 'package:apparule/src/core/data/api_viewer.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/messaging/data/conversation_json.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:dio/dio.dart';

/// The real messaging calls over `/api/v1` (api.md §2.8): the inbox and its
/// Requests folder, a thread, sending, deleting, accepting and declining,
/// starting a conversation, and finding people to message. An order row opens
/// the request's own thread (`/requests/{id}/messages`).
///
/// A reaction is saved by `PUT`/`DELETE .../messages/{id}/reaction` and read
/// back as the message's `my_reaction`.
class ConversationRepositoryApi implements ConversationRepository {
  ConversationRepositoryApi({
    required this._dio,
    required this._viewer,
    MediaUploader? uploader,
  }) : _uploader = uploader ?? MediaUploader(_dio);

  final Dio _dio;
  final MediaUploader _uploader;
  final ApiViewer _viewer;

  final Map<String, String> _accountIds = <String, String>{};
  final Set<String> _orderThreads = <String>{};
  final Set<String> _requestFolder = <String>{};
  final Set<String> _hidden = <String>{};
  final Map<String, String> _failedText = <String, String>{};
  final Map<String, String> _failedReply = <String, String>{};
  final Map<String, String> _reactions = <String, String>{};
  int _localCount = 0;

  static const int _pageSize = 20;

  Future<PagedPage<ConversationSummary>> _folderPage(
    String folder,
    String? cursor,
  ) => mapApiErrors(() async {
    final page = await fetchPage(
      _dio,
      '/api/v1/inbox',
      query: <String, Object?>{'folder': folder},
      cursor: cursor,
      limit: _pageSize,
    );
    final requests = folder == 'requests';
    final out = <ConversationSummary>[];
    for (final row in page.items) {
      final id = row['id'] as String;
      if (_hidden.contains(id)) continue;
      if (row['kind'] == 'order') _orderThreads.add(id);
      if (requests) _requestFolder.add(id);
      for (final p in listOf(row['participants'])) {
        final account = AccountRef.fromJson(p);
        _accountIds[account.username] = account.id;
      }
      out.add(summaryFromInbox(row, requests: requests));
    }
    return PagedPage<ConversationSummary>(out, page.nextCursor);
  });

  @override
  Future<PagedPage<ConversationSummary>> inboxPage({String? cursor}) =>
      _folderPage('primary', cursor);

  @override
  Future<PagedPage<ConversationSummary>> requestsPage({String? cursor}) =>
      _folderPage('requests', cursor);

  @override
  Future<ConversationThread> thread(String id) => mapApiErrors(() async {
    final me = await _viewer.me();
    if (_orderThreads.contains(id)) return _orderThread(id);
    final Response<Map<String, dynamic>> detail;
    try {
      detail = await _dio.get<Map<String, dynamic>>(
        '/api/v1/conversations/$id',
      );
    } on DioException catch (error) {
      // An order row the inbox has not listed yet: its id is a request id.
      if (error.response?.statusCode == 404) return _orderThread(id);
      rethrow;
    }
    final conversation = detail.data!;
    final members = <AccountRef>[];
    for (final m in listOf(conversation['members'])) {
      if (m['state'] == 'active' || m['state'] == 'requested') {
        final account = AccountRef.fromJson(mapOf(m['account']));
        _accountIds[account.username] = account.id;
        members.add(account);
      }
    }
    final others = members.where((m) => m.id != me.id).toList();
    final request = mapOf(conversation['request']);
    final requestSent =
        request['state'] == 'pending' && mapOf(request['from'])['id'] == me.id;
    final group = conversation['kind'] == 'group';
    final title =
        (conversation['title'] as String?) ??
        others.map((o) => o.displayName).join(', ');
    final isRequest =
        _requestFolder.contains(id) ||
        (request['state'] == 'pending' && !requestSent);
    return ConversationThread(
      summary: ConversationSummary(
        id: id,
        kind: group
            ? ConversationKind.group
            : isRequest
            ? ConversationKind.request
            : ConversationKind.direct,
        title: title,
        lastLine: '',
        lastAt: timeOf(conversation['created_at']),
        avatarAssets: <String>[
          for (final o in others.take(2))
            if (o.avatarUrl != null) o.avatarUrl!,
        ],
      ),
      members: <String>[for (final o in others) o.username],
      canSend: conversation['locked'] != true && !requestSent,
      requestSent: requestSent,
      memberAvatars: <String, String>{
        for (final m in members) m.username: m.avatar,
      },
      memberNames: <String, String>{
        for (final m in members) m.username: m.displayName,
      },
    );
  });

  ConversationThread _orderThread(String id) {
    _orderThreads.add(id);
    return ConversationThread(
      summary: ConversationSummary(
        id: id,
        kind: ConversationKind.order,
        title: '',
        lastLine: '',
        lastAt: DateTime.now(),
        avatarAssets: const <String>[],
        orderId: id,
      ),
      members: const <String>[],
    );
  }

  @override
  Future<PagedPage<Message>> messagesPage(
    String conversationId, {
    String? cursor,
  }) => mapApiErrors(() async {
    final me = await _viewer.me();
    if (_orderThreads.contains(conversationId)) {
      return _orderPage(conversationId, me, cursor);
    }
    final page = await fetchPage(
      _dio,
      '/api/v1/conversations/$conversationId/messages',
      query: <String, Object?>{'before': ?cursor},
      limit: _pageSize,
    );
    if (cursor == null && page.items.isNotEmpty) {
      await _dio.post<void>(
        '/api/v1/conversations/$conversationId/read',
        data: <String, Object?>{'message_id': page.items.first['id']},
      );
    }
    return PagedPage<Message>(<Message>[
      for (final json in page.items)
        _withReaction(messageFromJson(json, viewerId: me.id)),
    ], page.nextCursor);
  });

  /// An order thread's messages: the API lists them oldest first by offset
  /// and has no `before`, so the newest page is only reached by reading the
  /// thread through. The first page reads it again, holds it newest first,
  /// and every later page is cut from what is held.
  final Map<String, List<Message>> _orderHeld = <String, List<Message>>{};

  Future<PagedPage<Message>> _orderPage(
    String id,
    AccountRef me,
    String? cursor,
  ) async {
    if (cursor == null || !_orderHeld.containsKey(id)) {
      final oldestFirst = <Message>[];
      String? next;
      do {
        final page = await fetchPage(
          _dio,
          '/api/v1/requests/$id/messages',
          cursor: next,
        );
        oldestFirst.addAll(<Message>[
          for (final json in page.items) threadMessageFromJson(json, me: me),
        ]);
        next = page.nextCursor;
      } while (next != null);
      _orderHeld[id] = oldestFirst.reversed.toList();
    }
    return pageOfList(_orderHeld[id]!, cursor);
  }

  /// Remembers the reaction the API holds for the viewer on [message].
  Message _withReaction(Message message) {
    final emoji = message.reaction;
    if (emoji == null) {
      _reactions.remove(message.id);
    } else {
      _reactions[message.id] = emoji;
    }
    return message;
  }

  @override
  Future<Message> send(
    String conversationId,
    String text, {
    String? replyToId,
  }) async {
    final me = await _viewer.me();
    try {
      return await _post(conversationId, text, me, replyToId: replyToId);
    } on Object catch (error) {
      // A refusal the person can act on is thrown; a dropped connection
      // leaves a failed row they can retry.
      if (error is StateError) rethrow;
      final id = 'local-${_localCount++}';
      _failedText[id] = text;
      if (replyToId != null) _failedReply[id] = replyToId;
      return Message(
        id: id,
        author: me.username,
        kind: MessageKind.text,
        at: DateTime.now(),
        text: text,
        mine: true,
        state: MessageState.failed,
      );
    }
  }

  Future<Message> _post(
    String conversationId,
    String text,
    AccountRef me, {
    String? replyToId,
  }) => mapApiErrors(() async {
    if (_orderThreads.contains(conversationId)) {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/requests/$conversationId/messages',
        data: <String, Object?>{'body': text, 'reply_to_id': ?replyToId},
      );
      return threadMessageFromJson(response.data!, me: me);
    }
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/conversations/$conversationId/messages',
      data: <String, Object?>{
        'kind': 'text',
        'body': text,
        'reply_to_id': ?replyToId,
      },
    );
    return messageFromJson(response.data!, viewerId: me.id);
  });

  @override
  Future<Message> sendPhotos(
    String conversationId,
    List<String> paths, {
    String? text,
    String? replyToId,
  }) async {
    final me = await _viewer.me();
    return mapApiErrors(() async {
      final order = _orderThreads.contains(conversationId);
      final ids = await _uploader.uploadAll(
        <UploadSource>[for (final path in paths) UploadSource(path)],
        ticketPath: order
            ? '/api/v1/requests/$conversationId/attachments/tickets'
            : '/api/v1/conversations/$conversationId/attachments/tickets',
      );
      final caption = text?.trim() ?? '';
      if (order) {
        final posted = await _dio.post<Map<String, dynamic>>(
          '/api/v1/requests/$conversationId/messages',
          data: <String, Object?>{
            'media_ids': ids,
            if (caption.isNotEmpty) 'body': caption,
            'reply_to_id': ?replyToId,
          },
        );
        return threadMessageFromJson(posted.data!, me: me);
      }
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/conversations/$conversationId/messages',
        data: <String, Object?>{
          'kind': 'image',
          'media_ids': ids,
          if (caption.isNotEmpty) 'body': caption,
          'reply_to_id': ?replyToId,
        },
      );
      return messageFromJson(response.data!, viewerId: me.id);
    });
  }

  @override
  Future<Message> sendPost(String conversationId, String postId) async {
    final me = await _viewer.me();
    return mapApiErrors(() async {
      final response = await _dio.post<Map<String, dynamic>>(
        '/api/v1/conversations/$conversationId/messages',
        data: <String, Object?>{
          'kind': 'shared_post',
          'shared_ref': <String, Object?>{'type': 'post', 'id': postId},
        },
      );
      return messageFromJson(response.data!, viewerId: me.id);
    });
  }

  @override
  Future<Message> retry(String conversationId, String messageId) async {
    final text = _failedText[messageId];
    if (text == null) throw NotFoundError('No failed message $messageId');
    final me = await _viewer.me();
    final sent = await _post(
      conversationId,
      text,
      me,
      replyToId: _failedReply.remove(messageId),
    );
    _failedText.remove(messageId);
    return sent;
  }

  @override
  Future<void> delete(String conversationId) => mapApiErrors(() async {
    if (_requestFolder.contains(conversationId)) {
      await _dio.post<void>('/api/v1/conversations/$conversationId/decline');
      return;
    }
    final detail = await _dio.get<Map<String, dynamic>>(
      '/api/v1/conversations/$conversationId',
    );
    if (detail.data?['kind'] == 'group') {
      final me = await _viewer.me();
      await _dio.delete<void>(
        '/api/v1/conversations/$conversationId/members/${me.id}',
      );
    } else {
      // The API keeps a direct conversation; it leaves this person's inbox
      // for the session.
      _hidden.add(conversationId);
    }
  });

  @override
  Future<void> react(
    String conversationId,
    String messageId,
    String emoji,
  ) => mapApiErrors(() async {
    final path =
        '/api/v1/conversations/$conversationId/messages/$messageId/reaction';
    if (_reactions[messageId] == emoji) {
      await _dio.delete<void>(path);
      _reactions.remove(messageId);
    } else {
      await _dio.put<void>(path, data: <String, Object?>{'emoji': emoji});
      _reactions[messageId] = emoji;
    }
  });

  @override
  Future<void> deleteMessage(String conversationId, String messageId) =>
      mapApiErrors(
        () => _dio.delete<void>(
          '/api/v1/conversations/$conversationId/messages/$messageId',
        ),
      );

  @override
  Future<void> accept(String conversationId) => mapApiErrors(
    () => _dio.post<void>('/api/v1/conversations/$conversationId/accept'),
  );

  @override
  Future<void> decline(String conversationId) => mapApiErrors(
    () => _dio.post<void>('/api/v1/conversations/$conversationId/decline'),
  );

  @override
  Future<ConversationSummary> create(List<String> usernames, {String? title}) =>
      mapApiErrors(() async {
        final ids = <String>[
          for (final username in usernames) await _accountId(username),
        ];
        final response = await _dio.post<Map<String, dynamic>>(
          '/api/v1/conversations',
          data: <String, Object?>{
            'members': ids,
            if (title != null && title.trim().isNotEmpty) 'title': title.trim(),
          },
        );
        final conversation = response.data!;
        final me = await _viewer.me();
        final others = <AccountRef>[
          for (final m in listOf(conversation['members']))
            if (mapOf(m['account'])['id'] != me.id)
              AccountRef.fromJson(mapOf(m['account'])),
        ];
        return ConversationSummary(
          id: conversation['id'] as String,
          kind: conversation['kind'] == 'group'
              ? ConversationKind.group
              : ConversationKind.direct,
          title:
              conversation['title'] as String? ??
              others.map((o) => o.displayName).join(', '),
          lastLine: '',
          lastAt: timeOf(conversation['created_at']),
          avatarAssets: <String>[
            for (final o in others.take(2))
              if (o.avatarUrl != null) o.avatarUrl!,
          ],
        );
      });

  @override
  Future<GroupInfo> group(String id) => mapApiErrors(() async {
    final me = await _viewer.me();
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/conversations/$id',
    );
    final conversation = response.data!;
    final members = <GroupMember>[];
    var viewerActive = false;
    var viewerIsOwner = false;
    var owner = '';
    for (final m in listOf(conversation['members'])) {
      final account = AccountRef.fromJson(mapOf(m['account']));
      _accountIds[account.username] = account.id;
      final active = m['state'] == 'active';
      final isOwner = m['role'] == 'owner';
      if (account.id == me.id) {
        viewerActive = active;
        viewerIsOwner = isOwner;
        if (isOwner) owner = account.displayName;
        continue;
      }
      if (!active) continue;
      if (isOwner) owner = account.displayName;
      members.add(
        GroupMember(
          username: account.username,
          displayName: account.displayName,
          avatarAsset: account.avatar,
          role: isOwner ? GroupRole.owner : GroupRole.member,
        ),
      );
    }
    if (!viewerActive) throw NoAccessError('Removed from this group');
    members.sort(
      (a, b) => (b.role == GroupRole.owner ? 1 : 0).compareTo(
        a.role == GroupRole.owner ? 1 : 0,
      ),
    );
    final muted = conversation['muted_until'] != null;
    return GroupInfo(
      id: id,
      title:
          conversation['title'] as String? ??
          members.map((o) => o.displayName).join(', '),
      avatarAssets: <String>[
        for (final o in members.take(2))
          if (o.avatarAsset.isNotEmpty) o.avatarAsset,
      ],
      memberCount: members.length + 1,
      createdBy: owner,
      members: members,
      viewerIsOwner: viewerIsOwner,
      muted: muted,
    );
  });

  @override
  Future<void> setMuted(String id, {required bool muted}) =>
      mapApiErrors(() async {
        await _dio.patch<void>(
          '/api/v1/conversations/$id',
          data: <String, Object?>{
            'muted_until': muted
                ? DateTime.now()
                      .toUtc()
                      .add(const Duration(days: 3650))
                      .toIso8601String()
                : null,
          },
        );
      });

  @override
  Future<void> leave(String id) => mapApiErrors(() async {
    final me = await _viewer.me();
    await _dio.delete<void>('/api/v1/conversations/$id/members/${me.id}');
    _hidden.add(id);
  });

  @override
  Future<void> addMembers(String id, List<String> usernames) =>
      mapApiErrors(() async {
        await _dio.post<void>(
          '/api/v1/conversations/$id/members',
          data: <String, Object?>{
            'members': <String>[
              for (final username in usernames) await _accountId(username),
            ],
          },
        );
      });

  @override
  Future<void> removeMember(String id, String username) =>
      mapApiErrors(() async {
        await _dio.delete<void>(
          '/api/v1/conversations/$id/members/${await _accountId(username)}',
        );
      });

  Future<String> _accountId(String username) async {
    final known = _accountIds[username];
    if (known != null) return known;
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/profiles/$username',
    );
    final json = response.data!;
    final id = json['kind'] == 'designer'
        ? mapOf(json['designer'])['account_id'] as String
        : mapOf(json['account'])['id'] as String;
    return _accountIds[username] = id;
  }

  @override
  Future<List<MessagePerson>> people(String query) => mapApiErrors(() async {
    final rows = await fetchAll(
      _dio,
      '/api/v1/inbox/recipients',
      query: <String, Object?>{if (query.trim().isNotEmpty) 'q': query.trim()},
      maxPages: 2,
    );
    return <MessagePerson>[
      for (final row in rows)
        _person(AccountRef.fromJson(mapOf(row['account']))),
    ];
  });

  MessagePerson _person(AccountRef account) {
    _accountIds[account.username] = account.id;
    return MessagePerson(
      username: account.username,
      displayName: account.displayName,
      city: '',
      avatarAsset: account.avatar,
      isDesigner: account.isDesigner,
    );
  }

  @override
  Future<int> unreadCount() => mapApiErrors(() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/inbox/unread',
    );
    return (response.data?['primary'] as num?)?.toInt() ?? 0;
  });
}
