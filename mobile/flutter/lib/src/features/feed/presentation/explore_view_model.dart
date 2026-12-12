import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/designer_summary.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// What one Explore grid asks for: the search text, the tag chip, the
/// server's category and the near-me ranking. Equal asks share one list.
@immutable
class ExploreArgs {
  const ExploreArgs({
    this.query = '',
    this.tag,
    this.category,
    this.nearMe = true,
  });

  final String query;
  final String? tag;
  final String? category;
  final bool nearMe;

  @override
  bool operator ==(Object other) =>
      other is ExploreArgs &&
      other.query == query &&
      other.tag == tag &&
      other.category == category &&
      other.nearMe == nearMe;

  @override
  int get hashCode => Object.hash(query, tag, category, nearMe);
}

/// C3's ViewModel — pages of the recency grid over the search/filter tuple
/// (the screen owns the controls; each combination is one paged list off the
/// post repository, so mutations elsewhere re-rank honestly on invalidate).
// The family provider type has no public name.
// ignore: specify_nonobvious_property_types
final exploreViewModelProvider = AsyncNotifierProvider.autoDispose
    .family<ExploreNotifier, PagedState<Post>, ExploreArgs>(
      ExploreNotifier.new,
    );

class ExploreNotifier extends PagedNotifier<Post> {
  ExploreNotifier(this.args);

  final ExploreArgs args;

  @override
  Future<PagedPage<Post>> fetchPage(String? cursor) => ref
      .read(postRepositoryProvider)
      .explorePage(
        query: args.query,
        tag: args.tag,
        category: args.category,
        nearMe: args.nearMe,
        cursor: cursor,
      );

  @override
  Object keyOf(Post item) => item.id;
}

/// The Designers section of a search: pages of the designers a search finds.
// The family provider type has no public name.
// ignore: specify_nonobvious_property_types
final exploreDesignersProvider = AsyncNotifierProvider.autoDispose
    .family<ExploreDesignersNotifier, PagedState<DesignerSummary>, String>(
      ExploreDesignersNotifier.new,
    );

class ExploreDesignersNotifier extends PagedNotifier<DesignerSummary> {
  ExploreDesignersNotifier(this.query);

  final String query;

  @override
  Future<PagedPage<DesignerSummary>> fetchPage(String? cursor) =>
      ref.read(postRepositoryProvider).designersPage(query, cursor: cursor);

  @override
  Object keyOf(DesignerSummary item) => item.username;
}

// The C3 follow morph routes through `FollowGraphController`
// (follow_list_view_model.dart) — the ONE optimistic mutation path into
// the social graph (CLASS 1/2; D02 convergence). Its declared fan-out
// invalidates this family alongside C2's feed, so `viewer_follows` and
// the home feed re-derive without a restart. The interim
// `ExploreFollowController` (explore-family-only invalidation) is gone.
