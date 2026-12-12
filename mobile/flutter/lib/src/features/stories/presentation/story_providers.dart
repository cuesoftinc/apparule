import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/stories/data/story_repository.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

/// One account's unexpired stories, oldest first.
// ignore: specify_nonobvious_property_types
final storyGroupProvider = FutureProvider.autoDispose
    .family<StoryGroup, String>(
      (ref, username) => ref.watch(storyRepositoryProvider).group(username),
    );

/// Who saw one own item, newest first, in pages.
class StoryViewersNotifier extends PagedNotifier<StoryViewer> {
  StoryViewersNotifier(this.itemId);

  final String itemId;

  @override
  Future<PagedPage<StoryViewer>> fetchPage(String? cursor) =>
      ref.read(storyRepositoryProvider).viewersPage(itemId, cursor: cursor);

  @override
  Object keyOf(StoryViewer item) => item.username;
}

// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final storyViewersProvider = AsyncNotifierProvider.autoDispose
    .family<StoryViewersNotifier, PagedState<StoryViewer>, String>(
      StoryViewersNotifier.new,
    );

/// The story tray as the server has it: Home's tray, the own ring, whether
/// an own story is up and the own stories all read it, so a story posted or
/// deleted reaches every one through [storiesChanged].
final FutureProvider<List<StoryTrayEntry>> storyTrayProvider =
    FutureProvider.autoDispose<List<StoryTrayEntry>>(
      (ref) => ref.watch(storyRepositoryProvider).tray(),
    );

/// The serve ids of the sponsored story groups the viewer hid this session:
/// the Home tray drops their rings at once, the server never serves them again.
final NotifierProvider<HiddenStoryAds, Set<String>> hiddenStoryAdsProvider =
    NotifierProvider<HiddenStoryAds, Set<String>>(HiddenStoryAds.new);

/// The hidden sponsored story groups.
class HiddenStoryAds extends Notifier<Set<String>> {
  @override
  Set<String> build() => const <String>{};

  /// Remembers [serveId] as hidden.
  void hide(String serveId) => state = <String>{...state, serveId};
}

/// The signed-in account's own stories (the tray's own ring names it).
// ignore: specify_nonobvious_property_types
final ownStoryGroupProvider = FutureProvider.autoDispose<StoryGroup>((
  ref,
) async {
  final repo = ref.watch(storyRepositoryProvider);
  final tray = await ref.watch(storyTrayProvider.future);
  final own = tray.firstWhere((e) => e.kind == StoryTrayKind.own);
  return repo.group(own.username);
});

/// Whether a story of the signed-in account's is up: where no story can be
/// made, the own ring opens it, and with none up there is nothing to open.
final FutureProvider<bool> ownStoryUpProvider =
    FutureProvider.autoDispose<bool>((ref) async {
      final tray = await ref.watch(storyTrayProvider.future);
      return tray.any((e) => e.kind == StoryTrayKind.own && e.hasStory);
    });

/// Try Again on the signed-in account's own stories: the tray they are
/// found through is read again with them, since a failed tray read is never
/// retried on its own ([ownStoryGroupProvider] waits on it).
void retryOwnStories(void Function(ProviderOrFamily provider) invalidate) {
  invalidate(storyTrayProvider);
  invalidate(ownStoryGroupProvider);
}

/// A story of the signed-in account's was posted or deleted: the tray and
/// every story group read again. [invalidate] is a `ref.invalidate` or a
/// `container.invalidate`.
void storiesChanged(void Function(ProviderOrFamily provider) invalidate) {
  invalidate(storyTrayProvider);
  invalidate(storyGroupProvider);
}
