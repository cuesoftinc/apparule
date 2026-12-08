import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'curated_feed_view_model.g.dart';

/// The Home list's tabs: Following is the followed accounts' feed, For You
/// every visible look.
enum FeedTab { following, forYou }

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
