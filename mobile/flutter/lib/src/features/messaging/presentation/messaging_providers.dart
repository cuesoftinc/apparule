import 'dart:async' show unawaited;

import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// One inbox folder a page at a time. [catchUp] is how a ping or a poll
/// brings it up to date without dropping the pages the person has scrolled
/// through.
class InboxFolderNotifier extends PagedNotifier<ConversationSummary> {
  InboxFolderNotifier(this.folder);

  final MessagesFolder folder;

  @override
  Future<PagedPage<ConversationSummary>> fetchPage(String? cursor) {
    final repository = ref.read(conversationRepositoryProvider);
    return folder == MessagesFolder.primary
        ? repository.inboxPage(cursor: cursor)
        : repository.requestsPage(cursor: cursor);
  }

  @override
  Object keyOf(ConversationSummary item) => item.id;

  /// Folds a fresh first page into what is loaded: the rows it holds replace
  /// the loaded ones, and the loaded rows older than it stay. A row inside
  /// the fresh page's span that it no longer lists (left, declined) goes.
  Future<void> catchUp() async {
    if (state.value == null) return;
    final page = await fetchPage(null);
    final latest = state.value;
    if (latest == null || !ref.mounted) return;
    final fresh = page.items;
    final seen = <String>{for (final row in fresh) row.id};
    final tail = fresh.isEmpty ? null : fresh.last.lastAt;
    final older = <ConversationSummary>[
      if (page.nextCursor != null)
        for (final row in latest.items)
          if (!seen.contains(row.id) &&
              (tail == null || !row.lastAt.isAfter(tail)))
            row,
    ];
    state = AsyncData(
      latest.copyWith(
        items: <ConversationSummary>[...fresh, ...older],
        nextCursor: page.nextCursor == null
            ? null
            : latest.nextCursor ?? page.nextCursor,
      ),
    );
  }
}

/// The Primary folder.
final AsyncNotifierProvider<
  InboxFolderNotifier,
  PagedState<ConversationSummary>
>
inboxProvider =
    AsyncNotifierProvider.autoDispose<
      InboxFolderNotifier,
      PagedState<ConversationSummary>
    >(() => InboxFolderNotifier(MessagesFolder.primary));

/// The Requests folder.
final AsyncNotifierProvider<
  InboxFolderNotifier,
  PagedState<ConversationSummary>
>
requestsProvider =
    AsyncNotifierProvider.autoDispose<
      InboxFolderNotifier,
      PagedState<ConversationSummary>
    >(() => InboxFolderNotifier(MessagesFolder.requests));

/// Brings the folders that are open up to date after a message or a ping,
/// keeping the pages already loaded.
void catchUpInbox(WidgetRef ref) {
  for (final provider
      in <
        AsyncNotifierProvider<
          InboxFolderNotifier,
          PagedState<ConversationSummary>
        >
      >[
        inboxProvider,
        requestsProvider,
      ]) {
    if (ref.read(provider.exists)) {
      unawaited(ref.read(provider.notifier).catchUp().catchError((_) {}));
    }
  }
}

/// One thread's messages, newest first, a page at a time. Realtime arrivals
/// and the viewer's own sends go in at the front ([catchUp], [put]); older
/// pages are appended behind as the thread is scrolled up.
class ChatMessagesNotifier extends PagedNotifier<Message> {
  ChatMessagesNotifier(this.id);

  final String id;

  @override
  Future<PagedPage<Message>> fetchPage(String? cursor) =>
      ref.read(conversationRepositoryProvider).messagesPage(id, cursor: cursor);

  @override
  Object keyOf(Message item) => item.id;

  /// Reads the newest page and folds it in: messages already loaded are
  /// replaced by their fresh copy (a reaction, a deletion), new ones go in
  /// front, and everything older stays where it is. A gap (a whole page of
  /// news) starts the list over from the fresh page.
  Future<void> catchUp() async {
    if (state.value == null) return;
    final page = await fetchPage(null);
    final latest = state.value;
    if (latest == null || !ref.mounted) return;
    final known = <String>{for (final m in latest.items) m.id};
    final overlap = page.items.any((m) => known.contains(m.id));
    if (latest.items.isNotEmpty && !overlap && page.nextCursor != null) {
      state = AsyncData(
        PagedState<Message>(items: page.items, nextCursor: page.nextCursor),
      );
      return;
    }
    final fresh = <String, Message>{for (final m in page.items) m.id: m};
    state = AsyncData(
      latest.copyWith(
        items: <Message>[
          for (final m in page.items)
            if (!known.contains(m.id)) m,
          for (final m in latest.items) fresh[m.id] ?? m,
        ],
      ),
    );
  }

  /// Shows [message] as the newest, or in the place of the one with its id.
  void put(Message message, {String? replacing}) => mutate((items) {
    final at = items.indexWhere((m) => m.id == (replacing ?? message.id));
    if (at < 0) return <Message>[message, ...items];
    return <Message>[...items]..[at] = message;
  });

  /// Edits the loaded message [messageId] in place.
  void edit(String messageId, Message Function(Message message) change) =>
      mutate(
        (items) => <Message>[
          for (final m in items) m.id == messageId ? change(m) : m,
        ],
      );
}

/// A thread's messages (family key: the conversation id).
// The family provider type has no public name.
// ignore: specify_nonobvious_property_types
final chatMessagesProvider = AsyncNotifierProvider.autoDispose
    .family<ChatMessagesNotifier, PagedState<Message>, String>(
      ChatMessagesNotifier.new,
    );

/// The people New Message offers for a search `query`.
// The family provider type has no public name.
// ignore: specify_nonobvious_property_types
final messagePeopleProvider = FutureProvider.autoDispose
    .family<List<MessagePerson>, String>(
      (ref, query) => ref.watch(conversationRepositoryProvider).people(query),
    );

/// The conversation open in the detail pane of the iPad panes. It outlives a
/// resize, so a window that narrows and widens again keeps the thread.
final NotifierProvider<SelectedConversation, String?>
selectedConversationProvider = NotifierProvider<SelectedConversation, String?>(
  SelectedConversation.new,
);

class SelectedConversation extends Notifier<String?> {
  @override
  String? build() => null;

  // A notifier setter is the provider's whole write surface.
  // ignore: use_setters_to_change_properties
  void select(String? id) => state = id;
}

/// The look Message Designer attached to a chat (chat id to post id): it
/// sits above the composer and goes out as a card ahead of the next message.
final NotifierProvider<AttachedLooks, Map<String, String>>
attachedLookProvider = NotifierProvider<AttachedLooks, Map<String, String>>(
  AttachedLooks.new,
);

class AttachedLooks extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() => const <String, String>{};

  void attach(String chatId, String postId) =>
      state = <String, String>{...state, chatId: postId};

  void clear(String chatId) =>
      state = <String, String>{...state}..remove(chatId);
}

/// The Messages tab folders.
enum MessagesFolder { primary, requests }

/// The folder the Messages list shows. It outlives a resize or a rotation,
/// so the panes and the single column keep the same folder, and resets to
/// Primary when the list closes.
final NotifierProvider<MessagesFolderState, MessagesFolder>
messagesFolderProvider =
    NotifierProvider.autoDispose<MessagesFolderState, MessagesFolder>(
      MessagesFolderState.new,
    );

class MessagesFolderState extends Notifier<MessagesFolder> {
  @override
  MessagesFolder build() => MessagesFolder.primary;

  // A notifier setter is the provider's whole write surface.
  // ignore: use_setters_to_change_properties
  void select(MessagesFolder folder) => state = folder;
}

/// The group whose Group Info replaces the open thread in the detail pane
/// of the iPad panes, or null while the thread shows.
final NotifierProvider<OpenGroupInfo, String?> openGroupInfoProvider =
    NotifierProvider<OpenGroupInfo, String?>(OpenGroupInfo.new);

class OpenGroupInfo extends Notifier<String?> {
  @override
  String? build() => null;

  // A notifier setter is the provider's whole write surface.
  // ignore: use_setters_to_change_properties
  void open(String? id) => state = id;
}

/// A group's Group Info; refreshed after every change made on the screen.
// The family provider type has no public name.
// ignore: specify_nonobvious_property_types
final groupInfoProvider = FutureProvider.autoDispose.family<GroupInfo, String>(
  (ref, id) => ref.watch(conversationRepositoryProvider).group(id),
);
