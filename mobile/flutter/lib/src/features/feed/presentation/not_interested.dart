import 'package:apparule/src/core/async/intent_queue.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The posts the viewer said they are Not Interested in, this session: every
/// list that draws posts (Home, Explore, Reels) leaves them out THIS frame,
/// before the server answers, so the feed, Explore and Reels agree. The
/// wanted state is sent through the same [IntentQueue] as likes and saves:
/// rapid hide and Undo coalesce to the last, the server's idempotent set
/// applies it once, and a failed send returns the post.
final NotifierProvider<NotInterestedPosts, Set<String>>
notInterestedPostsProvider = NotifierProvider<NotInterestedPosts, Set<String>>(
  NotInterestedPosts.new,
);

class NotInterestedPosts extends Notifier<Set<String>> {
  late final IntentQueue<bool, void> _queue = IntentQueue<bool, void>(
    send: (id, on) =>
        ref.read(postRepositoryProvider).setNotInterested(id, on: on),
    onRolledBack: (id, confirmed, error) => _set(id, on: confirmed),
  );

  @override
  Set<String> build() {
    ref.watch(authSessionProvider.select((session) => session.value?.uid));
    return const <String>{};
  }

  void _set(String id, {required bool on}) {
    if (state.contains(id) == on) return;
    state = on ? <String>{...state, id} : (<String>{...state}..remove(id));
  }

  /// Hides [postId] now and sends the wanted state; throws only when the
  /// newest request failed (the post is back by then).
  Future<void> hide(String postId) => _request(postId, on: true);

  /// Undo: the post returns in place and the server forgets the signal.
  Future<void> restore(String postId) => _request(postId, on: false);

  Future<void> _request(String postId, {required bool on}) {
    final confirmed = state.contains(postId);
    _set(postId, on: on);
    return _queue.request(postId, on, confirmed: confirmed);
  }
}

/// [items] without the posts the viewer is Not Interested in.
List<T> withoutNotInterested<T>(
  List<T> items,
  Set<String> hidden,
  String Function(T item) idOf,
) => hidden.isEmpty
    ? items
    : <T>[
        for (final item in items)
          if (!hidden.contains(idOf(item))) item,
      ];

/// [value] with [drop] applied while it holds data, as a block does.
AsyncValue<T> withoutNotInterestedValue<T>(
  AsyncValue<T> value,
  Set<String> hidden,
  T Function(T data, Set<String> hidden) drop,
) {
  final data = value.value;
  if (hidden.isEmpty || data == null) return value;
  return AsyncData<T>(drop(data, hidden));
}

/// Not Interested from a post's menu: hides at once and offers Undo; a failed
/// send puts the post back and says so.
Future<void> hidePostNotInterested(
  BuildContext context,
  WidgetRef ref,
  String postId,
) async {
  final l10n = context.l10n;
  final messenger = ScaffoldMessenger.of(context);
  final hidden = ref.read(notInterestedPostsProvider.notifier);
  showAppToastOn(
    messenger,
    l10n.postNotInterestedDone,
    actionLabel: l10n.postNotInterestedUndo,
    onAction: () async {
      try {
        await hidden.restore(postId);
      } on Object {
        showAppToastOn(
          messenger,
          l10n.postNotInterestedFailed,
          kind: ToastKind.error,
        );
      }
    },
  );
  try {
    await hidden.hide(postId);
  } on Object {
    showAppToastOn(
      messenger,
      l10n.postNotInterestedFailed,
      kind: ToastKind.error,
    );
  }
}
