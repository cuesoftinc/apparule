import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The usernames this account blocked on this phone, kept from the moment a
/// block lands: every list that already holds another person's content leaves
/// them out at once, before and even without the re-read the block starts
/// (the API drops them on that read). Unblock takes the name back out. A
/// different account starts empty.
final NotifierProvider<BlockedAuthors, Set<String>> blockedAuthorsProvider =
    NotifierProvider<BlockedAuthors, Set<String>>(BlockedAuthors.new);

class BlockedAuthors extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    ref.watch(authSessionProvider.select((session) => session.value?.uid));
    return const <String>{};
  }

  void block(String username) =>
      state = <String>{...state, username.toLowerCase()};

  void unblock(String username) =>
      state = <String>{...state}..remove(username.toLowerCase());
}

/// Whether [username] is one of the [hidden] blocked names.
bool isBlockedAuthor(Set<String> hidden, String username) =>
    hidden.contains(username.toLowerCase());

/// [value] with [drop] applied while it holds data. A list reloading after a
/// block, or one whose reload failed, shows the cut list meanwhile; every
/// screen reads data before its loading or error state.
AsyncValue<T> withoutBlocked<T>(
  AsyncValue<T> value,
  Set<String> hidden,
  T Function(T data, bool Function(String username) blocked) drop,
) {
  final data = value.value;
  if (hidden.isEmpty || data == null) return value;
  return AsyncData<T>(drop(data, (name) => isBlockedAuthor(hidden, name)));
}
