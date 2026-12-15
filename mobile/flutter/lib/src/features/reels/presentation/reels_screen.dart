import 'dart:async' show Timer, unawaited;
import 'dart:math' as math;

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/paging/paged_notifier.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/share_links.dart';
import 'package:apparule/src/core/theme/app_theme.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/top_toast.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/confirm_sheet.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/feed_tabs.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/reel_player.dart';
import 'package:apparule/src/core/ui/reel_player_skeleton.dart';
import 'package:apparule/src/core/ui/reel_video.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/core/video/feed_sound.dart';
import 'package:apparule/src/core/video/reel_video_pool.dart';
import 'package:apparule/src/features/ads/presentation/boost_sheet.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/feed/data/deleted_posts.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/presentation/not_interested.dart';
import 'package:apparule/src/features/feed/presentation/send_to_sheet.dart';
import 'package:apparule/src/features/feed/presentation/social_sheets.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/measurements/presentation/create_chooser.dart';
import 'package:apparule/src/features/messaging/domain/conversation.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/presentation/follow_list_view_model.dart'
    show viewerFollowsAnyoneProvider;
import 'package:apparule/src/features/profile/presentation/profile_tiles.dart'
    show profileTilesProvider;
import 'package:apparule/src/features/reels/data/reel_repository.dart';
import 'package:apparule/src/features/reels/domain/reel.dart';
import 'package:apparule/src/features/reels/presentation/reel_comments_sheet.dart';
import 'package:apparule/src/features/reels/presentation/reel_engagement.dart';
import 'package:apparule/src/features/reels/presentation/reel_playlists.dart';
import 'package:apparule/src/features/safety/data/blocked_authors.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:apparule/src/routing/leave_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The least gap between the player card and the window edge or the rail's
/// side, and the gap to the comments panel on wide windows.
const double _playerMargin = 24;
const double _playerGap = 24;

/// The Header sits 12 below the card's top edge on the iPad frames.
const double _playerHeaderTop = 12;

/// The comments panel's share of the window beside the player on a tall
/// portrait window, kept between [_panelMin] and [_panelMax].
const double _panelShare = 0.33;
const double _panelMin = 360;
const double _panelMax = 420;

/// The comments card docked in the player's column on a medium window: its
/// side and bottom gaps, and its tallest height.
const double _dockGap = 8;
const double _dockMax = 600;

/// The comments panel's width in a window [windowWidth] wide.
double reelsPanelWidth(double windowWidth) =>
    (windowWidth * _panelShare).clamp(_panelMin, _panelMax).roundToDouble();

/// The card's top and bottom margin on the iPad frames: 24 on a 744 high
/// window (landscape), 38 on 1133 and 40 on 1194 (portrait).
double playerInset(double windowHeight) =>
    math.max<double>(24, (24 + (windowHeight - 744) / 28).roundToDouble());

/// The Reel a link or a tile named, read alone so it can lead the feed.
// ignore: specify_nonobvious_property_types
final reelByIdProvider = FutureProvider.autoDispose.family<Reel, String>(
  (ref, id) => ref.watch(reelRepositoryProvider).reel(id),
);

/// The two Reels tabs in the header.
enum ReelsTab { reels, following }

/// The Reels of a tab a page at a time; the pager asks for the next page
/// when the viewer is within [_reelsAhead] Reels of the end.
// The family provider type has no public name.
// ignore: specify_nonobvious_property_types
final reelsListProvider = AsyncNotifierProvider.autoDispose
    .family<ReelsListNotifier, PagedState<Reel>, ReelsTab>(
      ReelsListNotifier.new,
    );

/// How many Reels before the last one the next page is asked for.
const int _reelsAhead = 3;

class ReelsListNotifier extends PagedNotifier<Reel> {
  ReelsListNotifier(this.tab);

  final ReelsTab tab;

  @override
  Future<PagedPage<Reel>> fetchPage(String? cursor) => ref
      .read(reelRepositoryProvider)
      .reelsPage(following: tab == ReelsTab.following, cursor: cursor);

  @override
  Object keyOf(Reel item) => item.id;
}

/// The Reels tab: the Figma `Reels` frames. Full-screen vertical Reels that
/// snap one at a time, autoplay with the track filling, a Sound Toggle (tap
/// toggles sound, SI-2), the action rail, look tag, author, caption and
/// audio line, and the comments sheet; Loading, Empty and Error. The tab is
/// always drawn on its dark immersive ground, in Light too.
class ReelsScreen extends ConsumerStatefulWidget {
  const ReelsScreen({this.initialReelId, this.standalone = false, super.key});

  /// Opened over the shell by a link or a tile: the header offers Back.
  final bool standalone;

  /// A shared or tapped Reel plays first, the feed follows it.
  final String? initialReelId;

  @override
  ConsumerState<ReelsScreen> createState() => _ReelsScreenState();
}

class _ReelsScreenState extends ConsumerState<ReelsScreen>
    with SingleTickerProviderStateMixin {
  final PageController _pages = PageController();
  // A Reel's clock, not a decoration: Reduce Motion keeps its length.
  late final AnimationController _play = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 24),
    animationBehavior: AnimationBehavior.preserve,
  );
  ReelsTab _tab = ReelsTab.reels;
  int _index = 0;
  // Sound follows the session's choice; with none yet, the Reels tab plays
  // with sound and an opened Reel starts muted, as Instagram does.
  bool get _muted => ref.read(feedSoundProvider) ?? widget.standalone;

  void _toggleSound() =>
      ref.read(feedSoundProvider.notifier).setMuted(muted: !_muted);
  bool _held = false;

  /// Whether the comments are open: the panel beside the player on an
  /// expanded window, the card docked on the player on a medium one. Decided
  /// at the first wide build, then kept as the window crosses 840.
  bool? _commentsOpen;

  /// How far the playing clip is, 0 to 1, from the player's own position;
  /// null while no clip runs. The bar of a Reel with a clip follows only
  /// this, so it holds while the clip loads or buffers and never counts on a
  /// clock of its own.
  final ValueNotifier<double?> _videoProgress = ValueNotifier<double?>(null);
  final Set<String> _followed = <String>{};
  Timer? _toastTimer;
  String? _toast;

  @override
  void initState() {
    super.initState();
    unawaited(_play.repeat());
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _pages.dispose();
    _play.dispose();
    _videoProgress.dispose();
    super.dispose();
  }

  void _select(ReelsTab tab) {
    if (tab == _tab) return;
    setState(() {
      _tab = tab;
      _index = 0;
      _held = false;
    });
    _videoProgress.value = null;
    unawaited(_play.repeat());
  }

  /// Asks for the next page once the viewer is within [_reelsAhead] Reels of
  /// the last one loaded.
  void _loadAhead(int index, int length) {
    if (index >= length - _reelsAhead) {
      unawaited(ref.read(reelsListProvider(_tab).notifier).loadMore());
    }
  }

  void _onPage(int index, List<Reel> reels) {
    _loadAhead(index, reels.length);
    setState(() {
      _index = index;
      _held = false;
    });
    _videoProgress.value = null;
    _play
      ..duration = reels[index].duration
      ..value = 0;
    unawaited(_play.repeat());
  }

  void _hold({required bool on}) {
    setState(() => _held = on);
    if (on) {
      _play.stop();
    } else {
      unawaited(_play.repeat(min: 0, max: 1));
    }
  }

  /// [reel]'s playlist, read again when the one it carried went stale.
  ReelPlaylist _playlist(Reel reel) =>
      ReelPlaylists.of(reel, ref.read(reelPlaylistsProvider)[reel.id]);

  Future<void> _refreshPlaylist(String id) =>
      ref.read(reelPlaylistsProvider.notifier).refresh(id);

  Reel _of(Reel base) =>
      ReelEngagement.over(base, ref.watch(reelEngagementProvider)[base.id]);

  /// Reads the Reel back after a comment, so the rail shows its new count;
  /// a failed read keeps the count it had.
  Future<void> _recount(String id) async {
    try {
      await _apply((r) => r.reel(id));
    } on Object {
      return;
    }
  }

  Future<Reel> _apply(Future<Reel> Function(ReelRepository r) call) async {
    final updated = await call(ref.read(reelRepositoryProvider));
    ref.read(reelEngagementProvider.notifier).reconcile(updated);
    return updated;
  }

  /// The Figma `Reels · Reposted` Toast: a few seconds under the header.
  void _showToast(String message) {
    _toastTimer?.cancel();
    setState(() => _toast = message);
    _toastTimer = Timer(const Duration(seconds: 3), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  /// A tap on repost: phones toggle it at once with the in-player toast;
  /// medium and expanded windows ask on the Repost card first and answer
  /// with a toast at the top centre.
  Future<void> _repost(Reel reel) async {
    final l10n = context.l10n;
    if (context.windowClass.isCompact) {
      final on = !reel.reposted;
      final sent = runAction(
        context,
        () =>
            ref.read(reelEngagementProvider.notifier).setReposted(reel, on: on),
      );
      if (on) _showToast(l10n.reelsRepostedToast);
      if (!await sent && on && mounted) setState(() => _toast = null);
      return;
    }
    final chosen = await showRepostSheet(
      context,
      subjectId: reel.id,
      reposted: reel.reposted,
    );
    if (!chosen || !mounted) return;
    final on = !reel.reposted;
    try {
      await ref.read(reelEngagementProvider.notifier).setReposted(reel, on: on);
      if (!mounted) return;
      showTopToast(
        context,
        message: on ? l10n.reelsRepostedToast : l10n.repostRemovedToast,
        kind: on ? ToastKind.success : ToastKind.info,
      );
    } on Object {
      if (mounted) {
        showTopToast(
          context,
          message: l10n.repostFailedToast,
          kind: ToastKind.error,
        );
      }
    }
  }

  Future<void> _follow(Reel reel) async {
    setState(() => _followed.add(reel.designer));
    await ref
        .read(postRepositoryProvider)
        .setFollow(reel.designer, follow: true);
  }

  /// A Reel's ⋯. Someone else's Reel: Not Interested and Report; a block
  /// from the report's Sent state drops the Reel through the post-block
  /// step. One's own Reel (the server refuses a report on it, see
  /// [_mineOrUnread]): Boost Reel where the server said this session that
  /// promotion can be bought, Share, and Delete Reel behind a confirm.
  Future<void> _menu(Reel reel) async {
    SignedInViewer? viewer;
    try {
      viewer = await ref.read(signedInViewerProvider.future);
    } on Object {
      viewer = null;
    }
    if (!mounted) return;
    final mine = viewer != null && viewer.owns(reel.designer);
    final report = ref.read(capabilitiesProvider);
    final buy =
        report.allows(Capability.adsMedia) &&
        report.allows(Capability.buyPromotion);
    if (mine) {
      final l10n = context.l10n;
      final boost = viewer.canAdvertise && buy;
      final choice = await Sheet.show<_OwnReelOption>(
        context,
        title: l10n.copy065,
        child: Builder(
          builder: (sheet) => Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              if (boost)
                MenuItem(
                  icon: AppIcons.megaphone,
                  label: l10n.copy066,
                  onPressed: () =>
                      Navigator.of(sheet).pop(_OwnReelOption.boost),
                ),
              MenuItem(
                icon: AppIcons.send,
                label: l10n.reelsShare,
                onPressed: () => Navigator.of(sheet).pop(_OwnReelOption.share),
              ),
              if (reel.isReplay)
                MenuItem(
                  icon: reel.hostHidden ? AppIcons.eye : AppIcons.eyeOff,
                  label: reel.hostHidden ? l10n.replayShow : l10n.replayHide,
                  onPressed: () =>
                      Navigator.of(sheet).pop(_OwnReelOption.toggleHidden),
                ),
              MenuItem(
                icon: AppIcons.trash,
                label: l10n.reelDeleteAction,
                kind: MenuItemKind.destructive,
                onPressed: () => Navigator.of(sheet).pop(_OwnReelOption.delete),
              ),
            ],
          ),
        ),
      );
      if (!mounted) return;
      switch (choice) {
        case _OwnReelOption.boost:
          await showBoostSheet(context, postId: reel.id);
        case _OwnReelOption.share:
          await _share(reel, context);
        case _OwnReelOption.toggleHidden:
          await _setReplayHidden(reel, hidden: !reel.hostHidden);
        case _OwnReelOption.delete:
          await _delete(reel);
        case null:
          break;
      }
      return;
    }
    final choice = await Sheet.show<bool>(
      context,
      title: context.l10n.copy065,
      child: Builder(
        builder: (sheet) => Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            MenuItem(
              icon: AppIcons.eyeOff,
              label: context.l10n.postNotInterested,
              onPressed: () => Navigator.of(sheet).pop(true),
            ),
            MenuItem(
              icon: AppIcons.flag,
              label: context.l10n.postOptionsReport,
              kind: MenuItemKind.destructive,
              onPressed: () => Navigator.of(sheet).pop(false),
            ),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice) {
      await hidePostNotInterested(context, ref, reel.id);
      return;
    }
    await showReportSheet(
      context,
      ReportSubject(ReportSubjectKind.reel, reel.id),
      blockUsername: reel.designer,
      blockName: reel.displayName,
    );
  }

  /// Hide Replay or Show Replay: the host's own replay leaves viewers' reads or
  /// returns; the Reel is read back so the menu names the next choice.
  Future<void> _setReplayHidden(Reel reel, {required bool hidden}) async {
    final l10n = context.l10n;
    try {
      await ref
          .read(liveRepositoryProvider)
          .setReplayHidden(reel.id, hidden: hidden);
    } on Object {
      if (mounted) {
        showTopToast(
          context,
          message: l10n.replayChangeFailed,
          kind: ToastKind.error,
        );
      }
      return;
    }
    if (!mounted) return;
    showTopToast(
      context,
      message: hidden ? l10n.replayHiddenToast : l10n.replayShownToast,
      kind: ToastKind.success,
    );
    try {
      await _apply((r) => r.reel(reel.id));
    } on Object {
      return;
    }
  }

  /// Delete Reel, once the author confirmed: the Reel leaves the player, the
  /// profile grid and every feed at once, and a failure puts it back and says
  /// so. An opened Reel closes once it is gone.
  Future<void> _delete(Reel reel) async {
    final l10n = context.l10n;
    final sure = await showConfirmSheet(
      context,
      title: l10n.reelDeleteTitle,
      body: l10n.reelDeleteBody,
      confirmLabel: l10n.reelDeleteAction,
    );
    if (!sure || !mounted) return;
    final hidden = ref.read(deletedPostsProvider.notifier)..hide(reel.id);
    try {
      await ref.read(reelRepositoryProvider).delete(reel.id);
    } on Object {
      hidden.restore(reel.id);
      if (mounted) {
        showTopToast(
          context,
          message: l10n.reelDeleteFailed,
          kind: ToastKind.error,
        );
      }
      return;
    }
    ref.invalidate(profileTilesProvider);
    if (!mounted) return;
    // The toast sits on the root overlay, so it outlives an opened Reel
    // that closes.
    showTopToast(
      context,
      message: l10n.reelDeleteDone,
      kind: ToastKind.success,
    );
    if (widget.standalone) leaveScreen(context);
  }

  /// One more share, counted once per account; the rail shows the total the
  /// server answers with. A failed count leaves the old number.
  Future<void> _countShare(Reel reel) async {
    try {
      await _apply((r) => r.countShare(reel.id));
    } on Object {
      return;
    }
  }

  /// Send To: the reel's link goes into each chosen chat, or out to other
  /// apps through Share Link.
  Future<void> _share(Reel reel, BuildContext button) => showSendToSheet(
    button,
    ref,
    ShareTarget(
      id: reel.id,
      link: reelShareLink(reel.id),
      designer: MessagePerson(
        username: reel.designer,
        displayName: reel.displayName,
        city: '',
        avatarAsset: reel.avatarAsset,
        isDesigner: true,
      ),
      reportKind: null,
      sendsCard: false,
    ),
    onShared: () => _countShare(reel),
  );

  @override
  Widget build(BuildContext context) {
    ref
      ..watch(feedSoundProvider)
      // A playlist read again redraws its Reel with the fresh URL.
      ..watch(reelPlaylistsProvider);
    // Read with the Following list, so its empty state knows its words.
    final follows = _tab == ReelsTab.following
        ? ref.watch(viewerFollowsAnyoneProvider)
        : null;
    final dark = AppTheme.dark();
    final ground = context.windowClass.hasRail
        ? context.appColors.bgImmersive
        : dark.extension<AppColors>()!.bgImmersive;
    final paged = withoutNotInterestedValue<PagedState<Reel>>(
      withoutBlocked<PagedState<Reel>>(
        ref.watch(reelsListProvider(_tab)),
        ref.watch(blockedAuthorsProvider),
        (state, blocked) => state.copyWith(
          items: <Reel>[
            for (final r in state.items)
              if (!blocked(r.designer)) r,
          ],
        ),
      ),
      // A Reel deleted here leaves at once, as one the viewer hid does.
      <String>{
        ...ref.watch(notInterestedPostsProvider),
        ...ref.watch(deletedPostsProvider),
      },
      (state, hidden) => state.copyWith(
        items: withoutNotInterested<Reel>(state.items, hidden, (r) => r.id),
      ),
    );
    final listed = paged.whenData((state) => state.items);
    final firstId = widget.initialReelId;
    final first = firstId == null || _tab != ReelsTab.reels
        ? null
        : ref.watch(reelByIdProvider(firstId));
    // The named Reel leads; one that cannot be read leaves the feed as is.
    final hiddenIds = ref.watch(notInterestedPostsProvider);
    final deletedIds = ref.watch(deletedPostsProvider);
    final lead = switch (first?.value) {
      final l? when !hiddenIds.contains(l.id) && !deletedIds.contains(l.id) =>
        l,
      _ => null,
    };
    // It plays whatever the feed does: an empty, failed or still loading
    // list never covers it with Empty, Error or the skeleton.
    final rest = listed.value ?? const <Reel>[];
    // A linked Reel that does not exist, or the viewer may not see, is Not
    // Found as a post or a profile is, never the feed's own empty state.
    final missing = switch (first) {
      AsyncError(:final error) => isNotFound(error) || isNoAccess(error),
      _ => false,
    };
    final feed = missing
        ? const AsyncData<List<Reel>>(<Reel>[])
        : lead != null
        ? AsyncData<List<Reel>>(<Reel>[
            lead,
            for (final r in rest)
              if (r.id != lead.id) r,
          ])
        : first != null && first.isLoading
        ? const AsyncLoading<List<Reel>>()
        : listed;
    // The video, its scrims and the rail follow the app's theme (Figma
    // Light and Dark rows differ in the scrim); the header and the states
    // are always on the dark immersive ground.
    Widget onDark(Widget child) => Theme(data: dark, child: child);
    final stack = Stack(
      fit: StackFit.expand,
      children: <Widget>[
        switch (feed) {
          _ when missing => onDark(
            Builder(
              builder: (context) => Center(
                child: NotFoundState(
                  kind: EmptyStateKind.postUnavailable,
                  onBack: () => const HomeRoute().go(context),
                ),
              ),
            ),
          ),
          AsyncValue(:final value?) when value.isEmpty => onDark(
            Builder(
              builder: (context) =>
                  _stateOf(context, empty: true, follows: follows),
            ),
          ),
          AsyncValue(:final value?) => _pager(
            context,
            value,
            loadingMore: paged.value?.loadingMore ?? false,
          ),
          AsyncError() => onDark(
            Builder(builder: (context) => _stateOf(context, empty: false)),
          ),
          _ => onDark(ReelPlayerSkeleton(card: context.windowClass.hasRail)),
        },
        Positioned(
          left: 0,
          right: 0,
          top: 0,
          child: Padding(
            padding: EdgeInsets.only(
              top: context.windowClass.hasRail ? _playerHeaderTop : 0,
            ),
            child: SafeArea(
              bottom: false,
              child: onDark(
                Builder(
                  builder: (context) => _header(context, tabs: !missing),
                ),
              ),
            ),
          ),
        ),
        if (paged.value case final state?
            when state.items.isNotEmpty &&
                _index >= state.items.length - 1 &&
                state.loadMoreError != null)
          Positioned(
            left: 0,
            right: 0,
            top: MediaQuery.paddingOf(context).top + 44 + 8,
            child: Center(
              child: Button(
                label: context.l10n.homeTryAgain,
                kind: ButtonKind.secondary,
                size: ButtonSize.sm,
                onPressed: () => unawaited(
                  ref.read(reelsListProvider(_tab).notifier).retry(),
                ),
              ),
            ),
          ),
        if (_toast != null)
          Positioned(
            left: AppSpaceTokens.s16,
            right: AppSpaceTokens.s16,
            // Figma: 8 under the 44 high header, which sits under the
            // status bar.
            top: MediaQuery.paddingOf(context).top + 44 + 8,
            child: Center(
              child: SizedBox(
                width: 361,
                height: 52,
                child: AppToast(message: _toast!, kind: ToastKind.success),
              ),
            ),
          ),
      ],
    );
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      // The page draws its own text, so it brings the Material ancestor
      // (and the text style) a route outside the shell does not.
      child: Material(
        type: MaterialType.transparency,
        child: ColoredBox(
          color: ground,
          child: context.windowClass.hasRail
              ? _wide(context, dark, feed, stack)
              : stack,
        ),
      ),
    );
  }

  /// Medium and expanded windows: a rounded 9:16 player beside the rail,
  /// and on an expanded window the comments in a panel filling the width to
  /// the page margin (C84). With no Reel to play (Empty, Error) the card
  /// takes the whole region; Loading mirrors the player and the panel.
  Widget _wide(
    BuildContext context,
    ThemeData dark,
    AsyncValue<List<Reel>> feed,
    Widget stack,
  ) {
    final windowClass = context.windowClass;
    final size = MediaQuery.sizeOf(context);
    final reels = feed.value;
    final loading = reels == null && !feed.hasError;
    final current = reels == null || reels.isEmpty
        ? null
        : reels[_index.clamp(0, reels.length - 1)];
    final playing = current != null || loading;
    final open = (_commentsOpen ??= windowClass.isExpanded) && playing;
    final panel = open && windowClass.isExpanded;
    final docked = open && !windowClass.isExpanded && current != null;
    final inset = playerInset(size.height);
    final margin = AdaptiveMetrics.pageMargin(context.windowSize.width);
    final ios = AppPlatform.resolve(context).isIos;
    final clear = AdaptiveMetrics.railClear(
      ios: ios,
      leftInset: WindowInfo.maybeOf(context)?.leftInset ?? 0,
    );
    // The region starts at the rail's edge: the card keeps the rail gap at
    // its left and the page margin at the right.
    final start = math.max<double>(AdaptiveMetrics.railGap, _playerMargin - 8);
    final room = size.width - start - margin;
    final fromHeight = (size.height - 2 * inset) * 9 / 16;
    double width;
    double height;
    if (current == null && !loading) {
      width = math.max<double>(0, room);
      height = size.height - 2 * inset;
    } else if (panel && AdaptiveMetrics.isLandscape(context.windowSize)) {
      // Landscape splits the width as Figma does.
      width = math.max<double>(
        0,
        math.min(fromHeight, (room - _playerGap) / 2),
      );
      height = width * 16 / 9;
    } else if (panel) {
      // A tall portrait window gives the player all but the panel and the
      // full height; the 9:16 clip covers it.
      width = math.max<double>(
        0,
        math.min(
          fromHeight,
          room - _playerGap - reelsPanelWidth(context.windowSize.width),
        ),
      );
      height = size.height - 2 * inset;
    } else if (!AdaptiveMetrics.isLandscape(context.windowSize)) {
      // Portrait: the player takes the width beside the rail and the full
      // height; a 9:16 clip covers it (as a phone's taller screen does).
      final fromWidth = size.width - 2 * _playerMargin;
      width = math.max<double>(0, math.min(fromWidth, fromHeight * 1.12));
      height = size.height - 2 * inset;
    } else {
      width = math.max<double>(0, fromHeight);
      height = width * 16 / 9;
    }
    // One player in a portrait window fills the screen, as on a phone, with
    // the rail floating over it.
    final bleed = !panel && !AdaptiveMetrics.isLandscape(context.windowSize);
    if (bleed) {
      width = size.width;
      height = size.height;
    }
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final belowPlayer = (size.height - height) / AppSpaceTokens.s2;
    final player = SizedBox(
      width: width,
      height: height,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(bleed ? 0 : AppSpaceTokens.s32),
            child: ColoredBox(
              color: context.appColors.overlayScrim,
              child: MediaQuery.removePadding(
                context: context,
                removeTop: true,
                removeBottom: true,
                child: stack,
              ),
            ),
          ),
          if (docked)
            Positioned(
              left: _dockGap,
              right: _dockGap,
              bottom: _dockGap,
              height: math.min(_dockMax, height * 0.62),
              child: Theme(
                data: dark,
                child: ReelCommentsSheet(
                  key: ValueKey<String>(current.id),
                  reelId: current.id,
                  now: ref.read(clockProvider)(),
                  onClose: () => setState(() => _commentsOpen = false),
                  keyboardLift: math.max<double>(
                    0,
                    keyboard - belowPlayer - _dockGap,
                  ),
                  onCommented: () => unawaited(_recount(current.id)),
                ),
              ),
            ),
        ],
      ),
    );
    if (panel) {
      // The comments carry their own 16 sides, so their hearts meet the
      // page margin.
      return Padding(
        padding: EdgeInsetsDirectional.only(
          start: start,
          end: margin - AppSpaceTokens.s16,
        ),
        child: Row(
          spacing: _playerGap,
          children: <Widget>[
            player,
            Expanded(
              child: SizedBox(
                height: height,
                child: Theme(
                  data: dark,
                  child: current == null
                      ? const ReelCommentsPanelLoading()
                      : ReelCommentsSheet(
                          key: ValueKey<String>(current.id),
                          reelId: current.id,
                          now: ref.read(clockProvider)(),
                          panel: true,
                          keyboardLift: math.max<double>(
                            0,
                            keyboard - belowPlayer,
                          ),
                          onCommented: () => unawaited(_recount(current.id)),
                        ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    if (bleed) return SizedBox.expand(child: player);
    if (current == null && !loading) {
      return Padding(
        padding: EdgeInsetsDirectional.only(start: start, end: margin),
        child: Center(child: player),
      );
    }
    // One player: centred on the whole window when that clears the rail,
    // else in the space right of it.
    final windowWidth = context.windowSize.width;
    final windowLeft = (windowWidth - width) / 2;
    final fits = windowLeft >= clear + AdaptiveMetrics.railGap;
    return Align(
      alignment: fits ? AlignmentDirectional.centerStart : Alignment.center,
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          start: fits ? windowLeft - clear : 0,
        ),
        child: player,
      ),
    );
  }

  Widget _header(BuildContext context, {bool tabs = true}) {
    final l10n = context.l10n;
    final ink = context.appColors.textOnMedia;
    return AppHeader(
      style: AppHeaderStyle.reels,
      // The rail carries Create from medium windows up.
      leading: widget.standalone
          ? AppBackButton(
              onMedia: true,
              iconColor: ink,
              semanticLabel: l10n.screenBackLabel,
              onPressed: () => leaveScreen(context),
            )
          : context.windowClass.hasRail
          ? null
          : AppIconButton(
              icon: AppIcons.plus,
              size: AppIconButtonSize.l,
              style: AppIconButtonStyle.bare,
              iconColor: ink,
              semanticLabel: l10n.homeCreateLabel,
              onPressed: () => unawaited(showCreateChooser(context)),
            ),
      center: !tabs
          ? null
          : AppFeedTabs<ReelsTab>(
              tabs: <(ReelsTab, String)>[
                (ReelsTab.reels, l10n.reelsTabReels),
                (ReelsTab.following, l10n.reelsTabFollowing),
              ],
              selected: _tab,
              onChanged: _select,
            ),
    );
  }

  /// The empty, or failed, list. An empty Following list says why: the
  /// people followed have posted no Reels ([follows] true), or no one is
  /// followed yet (false); null, not yet known, says only that none are here.
  Widget _stateOf(BuildContext context, {required bool empty, bool? follows}) {
    final l10n = context.l10n;
    final ios = AppPlatform.resolve(context).isIos;
    // The iPad card centres the state in all its room (C84); the phone
    // keeps the Figma offset.
    final wide = context.windowClass.hasRail;
    return Align(
      alignment: wide ? Alignment.center : Alignment.topCenter,
      child: Padding(
        padding: EdgeInsets.only(top: wide ? 0 : (ios ? 256 : 287.5)),
        child: empty
            ? (_tab == ReelsTab.following
                  ? StateMessage(
                      kind: StateMessageKind.empty,
                      icon: AppIcons.video,
                      title: switch (follows) {
                        true => l10n.reelsFollowingQuietTitle,
                        false => l10n.reelsEmptyTitle,
                        null => l10n.reelsForYouEmptyTitle,
                      },
                      body: follows ?? false
                          ? l10n.reelsFollowingQuietBody
                          : l10n.reelsEmptyBody,
                      actionLabel: l10n.reelsFindDesigners,
                      onAction: () => const ExploreRoute().go(context),
                    )
                  : StateMessage(
                      kind: StateMessageKind.empty,
                      icon: AppIcons.video,
                      title: l10n.reelsForYouEmptyTitle,
                      body: l10n.reelsForYouEmptyBody,
                    ))
            : StateMessage(
                kind: StateMessageKind.error,
                icon: AppIcons.alertCircle,
                title: l10n.reelsErrorTitle,
                body: l10n.reelsErrorBody,
                actionLabel: l10n.homeTryAgain,
                onAction: () => ref.invalidate(reelsListProvider(_tab)),
              ),
      ),
    );
  }

  /// The next Reel's clip starts loading, paused, so the swipe lands on it;
  /// only once the current clip is playing, so the two never share the
  /// connection while the one on screen is still loading.
  void _warmNext(List<Reel> reels) {
    if (MediaQuery.disableAnimationsOf(context)) return;
    final current = reels[_index.clamp(0, reels.length - 1)];
    final started = (_videoProgress.value ?? 0) > 0;
    if (current.videoAsset != null && !started) return;
    final next = _index + 1;
    if (next >= reels.length) return;
    final reel = _of(reels[next]);
    final playlist = _playlist(reel);
    final url = playlist.url;
    if (url == null || url.isEmpty) return;
    // A stale URL is read again first; the fresh one is warmed next time.
    final staleAt = playlist.staleAt;
    if (staleAt != null && !DateTime.now().isBefore(staleAt)) {
      unawaited(_refreshPlaylist(reel.id));
      return;
    }
    ref.read(reelVideoPoolProvider).warm(url);
  }

  void _syncDuration(List<Reel> reels) {
    final d = reels[_index.clamp(0, reels.length - 1)].duration;
    if (_play.duration == d) return;
    _play.duration = d;
    if (!_held) unawaited(_play.repeat());
  }

  /// Whether [reel] is, or may be, the viewer's own: true while who is signed
  /// in is still being read, false once that read failed. An own Reel draws
  /// no Follow (the server refuses following oneself).
  static bool _mineOrUnread(Reel reel, AsyncValue<SignedInViewer> viewer) {
    if (!viewer.hasValue) return !viewer.hasError;
    return viewer.requireValue.owns(reel.designer);
  }

  Widget _pager(
    BuildContext context,
    List<Reel> reels, {
    bool loadingMore = false,
  }) {
    final l10n = context.l10n;
    final viewer = ref.watch(signedInViewerProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _syncDuration(reels);
      _warmNext(reels);
      _loadAhead(_index, reels.length);
    });
    final now = ref.read(clockProvider)();
    return PageView.builder(
      key: ValueKey<ReelsTab>(_tab),
      controller: _pages,
      scrollDirection: Axis.vertical,
      onPageChanged: (i) {
        if (i < reels.length) _onPage(i, reels);
      },
      itemCount: reels.length + (loadingMore ? 1 : 0),
      itemBuilder: (context, i) {
        if (i >= reels.length) {
          return ReelPlayerSkeleton(card: context.windowClass.hasRail);
        }
        final reel = _of(reels[i]);
        final current = i == _index;
        final playlist = _playlist(reel);
        final playing = current && playlist.url != null;
        return AnimatedBuilder(
          animation: playing ? _videoProgress : _play,
          builder: (context, _) => ReelPlayer(
            card: context.windowClass.hasRail,
            video: ReelVideo(
              key: ValueKey<String>('reel-video-${reel.id}'),
              poster: seedMediaImage(
                reel.posterAsset,
                width: ImageWidth.screen,
              ),
              url: playlist.url,
              staleAt: playlist.staleAt,
              onRefresh: () => _refreshPlaylist(reel.id),
              play: current,
              paused: _held,
              muted: _muted,
              priority: 2,
              // A Reel swiped away may report once more before it stops:
              // only the Reel on screen moves the bar.
              onProgress: current
                  ? (p) {
                      if (i != _index || !mounted) return;
                      final first = (_videoProgress.value ?? 0) <= 0;
                      _videoProgress.value = p;
                      if (first && (p ?? 0) > 0) _warmNext(reels);
                    }
                  : null,
              playLabel: l10n.reelsVideoPlay,
              retryLabel: l10n.reelsVideoRetry,
            ),
            authorName: reel.displayName,
            authorImage: seedMediaImageOrNull(
              reel.avatarAsset,
              width: ImageWidth.avatar,
            ),
            caption: reel.caption,
            audioLabel: l10n.reelsOriginalAudio(reel.displayName),
            // No Follow on an own Reel, or before it is known whose it is.
            following:
                _followed.contains(reel.designer) ||
                _tab == ReelsTab.following ||
                _mineOrUnread(reel, viewer),
            lookLabel: reel.lookLabel,
            likeCount: formatCount(reel.likes),
            commentCount: formatCount(reel.comments),
            repostCount: formatCount(reel.reposts),
            shareCount: formatCount(reel.shares),
            saveCount: formatCount(reel.saves),
            liked: reel.liked,
            reposted: reel.reposted,
            saved: reel.saved,
            muted: _muted,
            paused: current && _held,
            progress: !current
                ? 0
                : playing
                ? _videoProgress.value ?? 0
                : _play.value,
            smoothProgress: playing,
            moreLabel: l10n.homeCaptionMore,
            followLabel: l10n.reelsFollow,
            soundOffLabel: l10n.reelsSoundOff,
            soundOnLabel: l10n.reelsSoundOn,
            onTap: _toggleSound,
            onDoubleTap: () {
              if (!reel.liked) {
                unawaited(
                  runAction(
                    context,
                    () => ref
                        .read(reelEngagementProvider.notifier)
                        .setLiked(reel, on: true),
                  ),
                );
              }
            },
            onHold: (on) => current ? _hold(on: on) : null,
            onAuthor: () => unawaited(
              PublicProfileRoute(username: reel.designer).push<void>(context),
            ),
            onFollow: () => unawaited(runAction(context, () => _follow(reel))),
            onLook: () {
              final post = reel.lookPostId;
              if (post != null) {
                unawaited(
                  showLookSheet(
                    context,
                    postId: post,
                    title: reel.lookLabel?.split(' · ').first,
                  ),
                );
              }
            },
            onTryOn: reel.tryOnReady
                ? () => unawaited(
                    TryOnRoute(
                      postId: reel.lookPostId ?? reel.id,
                    ).push<void>(context),
                  )
                : null,
            tryOnLabel: l10n.tryOnPill,
            onLike: () => unawaited(
              runAction(
                context,
                () => ref
                    .read(reelEngagementProvider.notifier)
                    .setLiked(reel, on: !reel.liked),
              ),
            ),
            onComment: () {
              if (context.windowClass.hasRail) {
                setState(
                  () => _commentsOpen =
                      !(_commentsOpen ?? context.windowClass.isExpanded),
                );
                return;
              }
              unawaited(
                showReelCommentsSheet(
                  context,
                  reelId: reel.id,
                  now: now,
                  onCommented: () => unawaited(_recount(reel.id)),
                ),
              );
            },
            onRepost: () => unawaited(_repost(reel)),
            onShare: (button) => unawaited(_share(reel, button)),
            onSave: () => unawaited(
              runAction(
                context,
                () => ref
                    .read(reelEngagementProvider.notifier)
                    .setSaved(reel, on: !reel.saved),
              ),
            ),
            onMenu: () => unawaited(_menu(reel)),
            onToggleSound: _toggleSound,
          ),
        );
      },
    );
  }
}

/// What an own Reel's ⋯ offers.
enum _OwnReelOption { boost, share, toggleHidden, delete }
