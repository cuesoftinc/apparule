import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Where a Reel being posted is: the file going up, then the rules check.
/// Where a posting is: the file going up, waiting for the safety check to
/// start after a quiet spell, or the gate judging it.
enum ReelPostStage { uploading, safetyStarting, checking }

/// Reels: the viewer lists, like, repost and save toggles, share counts,
/// posting and the view counts a profile shows.
abstract class ReelRepository {
  /// One page of the Reels, ranked for the viewer; [following] limits them to
  /// designers the viewer follows. [cursor] is the previous page's
  /// `nextCursor`; null opens the first.
  Future<PagedPage<Reel>> reelsPage({bool following = false, String? cursor});

  Future<Reel> reel(String id);

  /// Sets the viewer's like to [on], idempotently, and reads the Reel back.
  Future<Reel> setLiked(String id, {required bool on});

  Future<Reel> setReposted(String id, {required bool on});

  Future<Reel> setSaved(String id, {required bool on});

  /// Counts the viewer's share of a Reel (once per account) and reads the
  /// Reel back with its new total.
  Future<Reel> countShare(String id);

  /// Posts a Reel by the viewer (designer accounts only): the recorded or
  /// picked clip at [videoPath], or a still at [posterAsset] where no clip
  /// exists (the sample world). The tagged [look] gives the Reel its price
  /// and turnaround.
  Future<Reel> post({
    required Duration duration,
    String? posterAsset,
    String? videoPath,
    String? caption,
    Post? look,
    ClipChoices? choices,
    void Function(ReelPostStage stage, double? fraction)? onStage,
  });

  /// Deletes an own Reel (a posting the person cancelled).
  Future<void> delete(String id);

  /// One page of the Reels of [username], newest first, with view counts.
  Future<PagedPage<Reel>> viewsPage(String username, {String? cursor});
}

/// Overridden per entrypoint (di.dart).
final reelRepositoryProvider = Provider<ReelRepository>(
  (ref) => throw UnimplementedError(
    'reelRepositoryProvider is overridden by fakeRepositoryOverrides',
  ),
);
