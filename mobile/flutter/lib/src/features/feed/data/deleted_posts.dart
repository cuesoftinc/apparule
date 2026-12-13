import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The ids of posts the viewer deleted on this phone, kept from the tap: every
/// list that holds a post leaves it out at once, before the API answers. A
/// failed delete takes the id back out. A different account starts empty.
final NotifierProvider<DeletedPosts, Set<String>> deletedPostsProvider =
    NotifierProvider<DeletedPosts, Set<String>>(DeletedPosts.new);

class DeletedPosts extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    ref.watch(authSessionProvider.select((session) => session.value?.uid));
    return const <String>{};
  }

  void hide(String postId) => state = <String>{...state, postId};

  void restore(String postId) => state = <String>{...state}..remove(postId);
}
