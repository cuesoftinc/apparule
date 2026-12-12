import 'package:apparule/src/core/async/intent_queue.dart';
import 'package:apparule/src/features/ads/presentation/ads_providers.dart';
import 'package:apparule/src/features/feed/presentation/comments_sheet.dart';
import 'package:apparule/src/features/feed/presentation/comments_view_model.dart';
import 'package:apparule/src/features/feed/presentation/explore_screen.dart';
import 'package:apparule/src/features/feed/presentation/explore_view_model.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/feed/presentation/home_side_column.dart'
    show suggestedDesignersProvider;
import 'package:apparule/src/features/feed/presentation/post_detail_view_model.dart';
import 'package:apparule/src/features/live_events/presentation/event_invites_screen.dart';
import 'package:apparule/src/features/live_events/presentation/fashion_weeks_screen.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/runway_rail.dart';
import 'package:apparule/src/features/messaging/data/messages_unread.dart';
import 'package:apparule/src/features/messaging/presentation/message_cards.dart';
import 'package:apparule/src/features/messaging/presentation/messaging_providers.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart';
import 'package:apparule/src/features/profile/presentation/notifications_view_model.dart';
import 'package:apparule/src/features/profile/presentation/profile_tiles.dart';
import 'package:apparule/src/features/profile/presentation/profile_view_model.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_view_model.dart';
import 'package:apparule/src/features/reels/presentation/reel_comments_sheet.dart';
import 'package:apparule/src/features/reels/presentation/reels_screen.dart';
import 'package:apparule/src/features/safety/data/blocked_authors.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/stories/presentation/story_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The one post-block step (Apple guideline 1.2): every block and unblock
/// goes through here, and the moment one succeeds every surface that lists
/// another person's content re-derives, so the blocked person's looks,
/// stories, Reels, comments, live, events, messages and profile leave the
/// screen at once (the server drops them) and come back after Unblock.
///
/// DECLARED fan-out, block and unblock alike:
///   · every Home list tab and the story tray,
///   · Explore and the Discover Reels,
///   · Reels (every tab) and a Reel's author tag in its comments,
///   · every post detail, comment list and comment sheet,
///   · the story groups and an own story's viewers,
///   · profiles (public and own) with their Reels, Reposts and Tagged tabs,
///     follow lists and the following set, and an ad's advertiser line,
///   · notifications and their unread dot,
///   · the inbox, requests, the unread count, recipients, group info and a
///     look shared in a chat,
///   · runways, the runway rail, events, event pages, guest lists, fashion
///     weeks and the live looks,
///   · the Blocked Accounts list.
/// The fan-out test pins this list, and block_fan_out_coverage_test.dart
/// fails on any provider that reads other people's content and is neither
/// here, derived from one here, nor named there as the viewer's own.
///
/// The shell keeps every branch mounted and Riverpod pauses, never disposes,
/// their providers, so a block that refreshed only its own screen would leave
/// Home and the other tabs listing the blocked person for the session.
final NotifierProvider<BlockActions, void> blockActionsProvider =
    NotifierProvider<BlockActions, void>(BlockActions.new);

class BlockActions extends Notifier<void> {
  @override
  void build() {}

  late final IntentQueue<bool, void> _queue = IntentQueue<bool, void>(
    send: (username, on) {
      final repository = ref.read(safetyRepositoryProvider);
      return on
          ? repository.block(username, from: _sources[username])
          : repository.unblock(username);
    },
    onRolledBack: (username, confirmed, error) => _local(username, confirmed),
    onIdle: (username) {
      _sources.remove(username);
      _fanOut();
    },
  );

  final Map<String, ReportSubject?> _sources = <String, ReportSubject?>{};

  void _local(String username, bool blocked) {
    final authors = ref.read(blockedAuthorsProvider.notifier);
    blocked ? authors.block(username) : authors.unblock(username);
  }

  /// Blocks [username] at once (their content leaves every list this
  /// frame) and sends it in the background; [from] is the content the block
  /// was made from, which the staff signal names. A failure restores them
  /// and throws.
  Future<void> block(String username, {ReportSubject? from}) {
    _sources[username] = from;
    _local(username, true);
    return _queue.request(username, true, confirmed: false);
  }

  /// Unblocks [username] at once; their content returns everywhere.
  Future<void> unblock(String username) {
    _local(username, false);
    return _queue.request(username, false, confirmed: true);
  }

  void _fanOut() {
    ref
      ..invalidate(homeFeedListProvider)
      ..invalidate(storyTrayProvider)
      ..invalidate(suggestedDesignersProvider)
      ..invalidate(exploreViewModelProvider)
      ..invalidate(exploreDesignersProvider)
      ..invalidate(discoverReelsProvider)
      ..invalidate(reelsListProvider)
      ..invalidate(reelByIdProvider)
      ..invalidate(reelDesignerProvider)
      ..invalidate(postDetailViewModelProvider)
      ..invalidate(commentsViewModelProvider)
      ..invalidate(commentsForProvider)
      ..invalidate(storyGroupProvider)
      ..invalidate(storyViewersProvider)
      ..invalidate(publicProfileViewModelProvider)
      ..invalidate(profileViewModelProvider)
      ..invalidate(profileTilesProvider)
      ..invalidate(adAdvertiserLineProvider)
      ..invalidate(followListProvider)
      ..invalidate(viewerFollowingSetProvider)
      ..invalidate(notificationsViewModelProvider)
      ..invalidate(homeUnreadNotificationsProvider)
      ..invalidate(inboxProvider)
      ..invalidate(requestsProvider)
      ..invalidate(messagesUnreadCountProvider)
      ..invalidate(messagePeopleProvider)
      ..invalidate(groupInfoProvider)
      ..invalidate(sharedPostProvider)
      ..invalidate(runwaysProvider)
      ..invalidate(runwayRailProvider)
      ..invalidate(eventsListProvider)
      ..invalidate(eventDetailProvider)
      ..invalidate(guestListProvider)
      ..invalidate(ticketSalesProvider)
      ..invalidate(eventInvitesProvider)
      ..invalidate(myInvitesProvider)
      ..invalidate(designerSearchProvider)
      ..invalidate(fashionWeeksListProvider)
      ..invalidate(fashionWeekDetailProvider)
      ..invalidate(weekEventsProvider)
      ..invalidate(runwayWeeksProvider)
      ..invalidate(lookProvider)
      ..invalidate(blockedAccountsProvider);
  }
}
