import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'curated_feed_view_model.g.dart';

/// The Figma `Feed Tabs` axis: Following is the followed-designer feed
/// (`HomeFeedViewModel`), For You and Runways read the whole corpus.
enum FeedTab { following, forYou, runways }

/// The style tag the Runways tab filters on.
const String runwayTag = 'runway';

/// The For You and Runways tabs: every post, nearest designers first, the
/// Runways tab narrowed to the runway tag. Engagement mutations route through
/// `EngagementActions`, whose fan-out invalidates this family.
@riverpod
Future<List<Post>> curatedFeedViewModel(Ref ref, FeedTab tab) async {
  assert(tab != FeedTab.following, 'Following reads homeFeedViewModel');
  final results = await ref
      .watch(postRepositoryProvider)
      .explore(tag: tab == FeedTab.runways ? runwayTag : null, nearMe: true);
  return results.posts;
}

/// The tab the home feed should open on next: a publish asks for Following,
/// where the author's new post leads; the feed consumes the request.
@Riverpod(keepAlive: true)
class FeedLandingTab extends _$FeedLandingTab {
  @override
  FeedTab? build() => null;

  // A notifier method reads as an action at its call sites, not a setter.
  // ignore: use_setters_to_change_properties
  void request(FeedTab tab) => state = tab;

  void clear() => state = null;
}
