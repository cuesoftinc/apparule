import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Stories: the tray, a group, seen state, viewers, posting and deleting.
/// Areas may add methods; none are renamed or removed.
abstract class StoryRepository {
  /// Live ring first, then Your Story, then followed (unseen before seen).
  Future<List<StoryTrayEntry>> tray();

  /// The unexpired items of [username], oldest first.
  Future<StoryGroup> group(String username);

  /// Marks one item seen; its ring turns grey when all are seen.
  Future<void> markSeen(String itemId);

  /// Who saw an own item, a page at a time, newest first.
  Future<PagedPage<StoryViewer>> viewersPage(String itemId, {String? cursor});

  /// Posts an own story from a look still or a picked photo. [onStage] hears
  /// the file going up (with its share, 0 to 1) and then the gate judging it.
  Future<StoryItem> post({
    required String mediaAsset,
    String? caption,
    String? lookPostId,
    StoryAudience audience = StoryAudience.followers,
    void Function(StoryPostStage stage, double? fraction)? onStage,
  });

  /// Answers an item with a message or one quick reaction: a direct message
  /// with a story reference, never a public comment (D67).
  Future<void> reply(String itemId, {String? body, String? reaction});

  /// Deletes an own item.
  Future<void> delete(String itemId);
}

/// Overridden per entrypoint (di.dart).
final storyRepositoryProvider = Provider<StoryRepository>(
  (ref) => throw UnimplementedError(
    'storyRepositoryProvider is overridden by fakeRepositoryOverrides',
  ),
);
