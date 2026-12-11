import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The Primary folder.
final FutureProvider<List<ConversationSummary>> inboxProvider =
    FutureProvider.autoDispose<List<ConversationSummary>>(
      (ref) => ref.watch(conversationRepositoryProvider).inbox(),
    );

/// The Requests folder.
final FutureProvider<List<ConversationSummary>> requestsProvider =
    FutureProvider.autoDispose<List<ConversationSummary>>(
      (ref) => ref.watch(conversationRepositoryProvider).requests(),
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
