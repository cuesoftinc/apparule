import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The unread conversation count the Messages tab dot reads.
final messagesUnreadCountProvider = FutureProvider<int>(
  (ref) => ref.watch(conversationRepositoryProvider).unreadCount(),
);
