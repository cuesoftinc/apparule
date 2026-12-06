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
