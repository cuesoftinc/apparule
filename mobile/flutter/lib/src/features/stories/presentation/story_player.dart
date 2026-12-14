import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/share_links.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_composer.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/look_tag_chip.dart';
import 'package:apparule/src/core/ui/media_action.dart';
import 'package:apparule/src/core/ui/media_overlay.dart';
import 'package:apparule/src/core/ui/quick_reactions.dart';
import 'package:apparule/src/core/ui/reel_video.dart';
import 'package:apparule/src/core/ui/share_origin.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_image.dart';
import 'package:apparule/src/core/ui/sound_toggle.dart';
import 'package:apparule/src/core/ui/story_progress_bar.dart';
import 'package:apparule/src/core/ui/story_viewer_header.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/presentation/social_sheets.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:apparule/src/features/stories/data/story_repository.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:apparule/src/features/stories/presentation/story_playlists.dart';
import 'package:apparule/src/features/stories/presentation/story_providers.dart';
import 'package:apparule/src/features/stories/presentation/story_states.dart';
import 'package:apparule/src/features/stories/presentation/story_viewers_sheet.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus/share_plus.dart';

/// The key of your own story's player: it carries the player's state between
/// the phone page and the tablet viewer when the window crosses 600.
final GlobalKey ownStoryPlayerKey = GlobalKey(debugLabel: 'own story player');

/// StoryPlayer — one account's stories as the Figma `Story Viewer` frames
/// draw them: a 9:16 picture with its scrims, the progress segments, the
/// header, the caption and tagged look, and under it the reply bar (or, on
/// your own story, the Seen by strip). A photo plays 5 s on a clock; a clip
/// plays its length (SI-1), its segment following the player's own position,
/// so the bar holds while the clip loads or buffers or waits for a tap, and
/// the next item comes when the clip ends. A tap on the left third goes
/// back, anywhere else forward; a hold pauses; a swipe down closes, and on
/// your own story a swipe up opens the viewers. When the last item ends it
/// asks for the next person.
class StoryPlayer extends ConsumerStatefulWidget {
  const StoryPlayer({
    required this.group,
    required this.onClose,
    required this.onNextPerson,
    required this.onPreviousPerson,
    this.own = false,
    this.active = true,
    super.key,
  });

  final StoryGroup group;
  final bool own;

  /// Only the page on screen runs its clock and marks items seen.
  final bool active;
  final VoidCallback onClose;
  final VoidCallback onNextPerson;
  final VoidCallback onPreviousPerson;

  @override
  ConsumerState<StoryPlayer> createState() => _StoryPlayerState();
}

class _StoryPlayerState extends ConsumerState<StoryPlayer>
    with SingleTickerProviderStateMixin {
  // A story's clock, not a decoration: Reduce Motion keeps its length.
  late final AnimationController _play =
      AnimationController(
        vsync: this,
        animationBehavior: AnimationBehavior.preserve,
      )..addStatusListener((status) {
        if (status == AnimationStatus.completed) _next();
      });
  final TextEditingController _reply = TextEditingController();
  final FocusNode _focus = FocusNode();
  int _index = 0;
  bool _held = false;
  bool _sheetOpen = false;
  bool _muted = true;
  bool _liked = false;
  bool _sent = false;

  List<StoryItem> get _items => widget.group.items;
  StoryItem get _item => _items[_index.clamp(0, _items.length - 1)];
  bool get _replying => _focus.hasFocus;
  bool get _paused =>
      !widget.active || _held || _replying || _sheetOpen || _items.isEmpty;

  /// A clip's segment is its position, not the clock.
  bool get _followsVideo => _item.video && _item.videoUrl != null;

  @override
  void initState() {
    super.initState();
    final firstUnseen = _items.indexWhere((i) => !i.seen);
    _index = widget.own || firstUnseen < 0 ? 0 : firstUnseen;
    _focus.addListener(_sync);
    if (_items.isNotEmpty) _start();
  }

  @override
  void didUpdateWidget(StoryPlayer old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active) {
      if (widget.active) _markSeen();
      _sync();
    }
  }

  @override
  void dispose() {
    _focus.dispose();
    _reply.dispose();
    _play.dispose();
    super.dispose();
  }

  void _markSeen() {
    if (widget.own || !widget.active) return;
    unawaited(ref.read(storyRepositoryProvider).markSeen(_item.id));
  }

  void _start() {
    _play
      ..duration = _item.playFor
      ..value = 0;
    _markSeen();
    _sync();
    setState(() => _sent = false);
  }

  void _sync() {
    if (!mounted) return;
    if (_paused || _followsVideo) {
      _play.stop();
    } else if (!_play.isAnimating) {
      unawaited(_play.forward());
    }
    setState(() {});
  }

  void _next() {
    if (!mounted) return;
    if (_index < _items.length - 1) {
      _index++;
      _start();
    } else {
      widget.onNextPerson();
    }
  }

  void _previous() {
    if (_index > 0) {
      _index--;
      _start();
    } else {
      widget.onPreviousPerson();
      _play.value = 0;
    }
  }

  Future<void> _send({String? body, String? reaction}) async {
    final ok = await runAction(
      context,
      () => ref
          .read(storyRepositoryProvider)
          .reply(_item.id, body: body, reaction: reaction),
    );
    if (!ok || !mounted) return;
    _reply.clear();
    _focus.unfocus();
    setState(() => _sent = true);
  }

  Future<void> _openViewers() async {
    setState(() => _sheetOpen = true);
    _sync();
    final deleted = await showStoryViewersSheet(context, item: _item);
    if (!mounted) return;
    if (deleted) {
      widget.onClose();
      return;
    }
    setState(() => _sheetOpen = false);
    _sync();
  }

  Future<void> _share(BuildContext button) async {
    final link = storyShareLink(widget.group.username);
    final origin = shareOrigin(button);
    try {
      await SharePlus.instance.share(
        ShareParams(text: link, sharePositionOrigin: origin),
      );
    } on Object {
      return;
    }
  }

  void _menu() {
    if (widget.own) {
      unawaited(_openViewers());
    } else {
      unawaited(_report());
    }
  }

  // The story holds while the Report Sheet is up, as it does under the
  // viewers sheet; a blocked author's stories leave with the viewer, as after
  // a direct block.
  Future<void> _report() async {
    final item = _item;
    setState(() => _sheetOpen = true);
    _sync();
    final blocked = await showReportSheet(
      context,
      ReportSubject(ReportSubjectKind.story, item.id),
      blockUsername: widget.group.username,
      blockName: item.displayName,
      blockImage: seedMediaImageOrNull(
        item.avatarAsset,
        width: ImageWidth.avatar,
      ),
    );
    if (!mounted) return;
    if (blocked) {
      widget.onClose();
      return;
    }
    setState(() => _sheetOpen = false);
    _sync();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final m = StoryMetrics(context);
    final item = _item;
    final playlist = StoryPlaylists.of(
      item,
      ref.watch(storyPlaylistsProvider.select((m) => m[item.id])),
    );
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final now = ref.read(clockProvider)();
    final replyBottom = _replying ? keyboard + 12 : m.replyBottom;
    final lookTop = m.mediaBottom - 56;
    final captionBottom = item.lookLabel != null
        ? lookTop - 12
        : m.mediaBottom - 24;
    final shadow = <Shadow>[
      Shadow(
        color: colors.overlayShadow,
        offset: const Offset(0, 1),
        blurRadius: 3,
      ),
    ];
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Positioned(
          left: 0,
          right: 0,
          top: m.top,
          height: m.mediaHeight,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) {
              if (_replying) {
                _focus.unfocus();
              } else if (d.localPosition.dx < m.size.width / 3) {
                _previous();
              } else {
                _next();
              }
            },
            onLongPressStart: (_) {
              _held = true;
              _sync();
            },
            onLongPressEnd: (_) {
              _held = false;
              _sync();
            },
            onVerticalDragEnd: (d) {
              final v = d.primaryVelocity ?? 0;
              if (v > 300) widget.onClose();
              if (v < -300 && widget.own) unawaited(_openViewers());
            },
            child: ClipRRect(
              borderRadius: m.mediaRadius,
              child: Stack(
                fit: StackFit.expand,
                children: <Widget>[
                  if (item.video && item.videoUrl != null)
                    ReelVideo(
                      key: ValueKey<String>('story-video-${item.id}'),
                      poster: seedMediaImage(
                        item.mediaAsset,
                        width: ImageWidth.screen,
                      ),
                      url: playlist.url,
                      // A signed URL goes stale: read again before a
                      // player opens it, and once when it fails to load.
                      staleAt: playlist.staleAt,
                      onRefresh: () => ref
                          .read(storyPlaylistsProvider.notifier)
                          .refresh(item),
                      play: widget.active,
                      paused: _held || _replying || _sheetOpen,
                      muted: _muted,
                      loop: false,
                      priority: 3,
                      // The segment is the clip's position: it holds while
                      // the clip loads or buffers, and reaching the end
                      // (1, the controller completing) moves on.
                      onProgress: (p) {
                        if (p == null || !mounted || _item.id != item.id) {
                          return;
                        }
                        _play.value = p;
                      },
                      playLabel: l10n.reelsVideoPlay,
                      retryLabel: l10n.reelsVideoRetry,
                    )
                  else
                    SkeletonImage(
                      image: seedMediaImage(
                        item.mediaAsset,
                        width: ImageWidth.screen,
                      ),
                      tone: SkeletonTone.onMedia,
                      gapless: true,
                    ),
                  const Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: 114,
                    child: MediaOverlay(kind: MediaOverlayKind.fadeTop),
                  ),
                  const Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    height: 260,
                    child: MediaOverlay(kind: MediaOverlayKind.fadeBottom),
                  ),
                ],
              ),
            ),
          ),
        ),
        Positioned(
          left: AppLayoutTokens.pageMargin,
          right: AppLayoutTokens.pageMargin,
          top: m.progressTop,
          child: AnimatedBuilder(
            animation: _play,
            builder: (context, _) => StoryProgressBar(
              count: _items.length,
              current: _index,
              progress: _play.value,
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: m.headerTop,
          child: StoryViewerHeader(
            name: item.displayName,
            image: seedMediaImageOrNull(
              item.avatarAsset,
              width: ImageWidth.avatar,
            ),
            age: formatAgo(item.createdAt, now: now),
            onAuthor: () => PublicProfileRoute(
              username: widget.group.username,
            ).push<void>(context),
            onMenu: _menu,
            onClose: widget.onClose,
            menuLabel: l10n.storyMenuLabel,
            closeLabel: l10n.storyCloseLabel,
          ),
        ),
        if (item.video)
          PositionedDirectional(
            end: AppSpaceTokens.s16,
            top: m.headerTop + 56,
            child: SizedBox.square(
              dimension: AppLayoutTokens.touchTarget,
              child: SoundToggle(
                muted: _muted,
                mutedLabel: l10n.storyMute,
                unmutedLabel: l10n.storyUnmute,
                onPressed: () => setState(() => _muted = !_muted),
              ),
            ),
          ),
        if (item.caption != null && item.caption!.isNotEmpty)
          Positioned(
            left: AppLayoutTokens.pageMargin,
            right: AppLayoutTokens.pageMargin,
            bottom: m.size.height - captionBottom,
            child: Text(
              item.caption!,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: type.body.copyWith(
                color: colors.textOnMedia,
                shadows: shadow,
              ),
            ),
          ),
        if (item.lookLabel != null)
          PositionedDirectional(
            start: AppLayoutTokens.pageMargin - AppSpaceTokens.s4,
            top: lookTop,
            child: LookTagChip(
              label: item.lookLabel!,
              onPressed: item.lookPostId == null
                  ? null
                  : () => unawaited(
                      showLookSheet(context, postId: item.lookPostId!),
                    ),
            ),
          ),
        if (_replying && !widget.own)
          Positioned(
            left: m.replyInset,
            right: m.replyInset,
            bottom: replyBottom + 56,
            child: QuickReactions(
              onReact: (emoji) => unawaited(_send(reaction: emoji)),
            ),
          ),
        Positioned(
          left: m.replyInset,
          right: m.replyInset,
          bottom: replyBottom,
          child: widget.own
              ? _SeenByStrip(
                  item: item,
                  onPressed: () => unawaited(_openViewers()),
                )
              : AppComposer(
                  variant: AppComposerVariant.onMedia,
                  controller: _reply,
                  focusNode: _focus,
                  state: _sent ? AppComposerState.sent : AppComposerState.empty,
                  hint: l10n.storyReplyHint,
                  sentLabel: l10n.storyReplySent,
                  onSend: (text) => unawaited(_send(body: text)),
                  trailing: <Widget>[
                    MediaAction(
                      kind: MediaActionKind.like,
                      layout: MediaActionLayout.rail,
                      active: _liked,
                      semanticLabel: l10n.storyLikeLabel,
                      onPressed: () {
                        setState(() => _liked = !_liked);
                        if (_liked) unawaited(_send(reaction: '❤️'));
                      },
                    ),
                    Builder(
                      builder: (button) => MediaAction(
                        kind: MediaActionKind.share,
                        layout: MediaActionLayout.rail,
                        semanticLabel: l10n.storyShareLabel,
                        onPressed: () => unawaited(_share(button)),
                      ),
                    ),
                  ],
                ),
        ),
      ],
    );
  }
}

class _SeenByStrip extends ConsumerWidget {
  const _SeenByStrip({required this.item, required this.onPressed});

  final StoryItem item;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final viewers = ref.watch(storyViewersProvider(item.id)).value?.items;
    final count = item.viewCount ?? viewers?.length ?? 0;
    final reactions = viewers?.where((v) => v.reaction != null).length ?? 0;
    final faces = (viewers ?? const <StoryViewer>[]).take(3).toList();
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.circular(context.appRadii.md),
      semanticLabel: l10n.storySeenBy(count),
      builder: (context, state) => ConstrainedBox(
        constraints: const BoxConstraints(
          minHeight: AppLayoutTokens.touchTarget,
        ),
        child: Row(
          children: <Widget>[
            SizedBox(
              width: 76,
              height: 32,
              child: Stack(
                children: <Widget>[
                  for (var i = 0; i < faces.length; i++)
                    PositionedDirectional(
                      start: i * 22.0,
                      child: Avatar(
                        name: faces[i].displayName,
                        image: seedMediaImageOrNull(
                          faces[i].avatarAsset,
                          width: ImageWidth.avatar,
                        ),
                        size: AvatarSize.s32,
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: AppSpaceTokens.s16),
            Flexible(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    l10n.storySeenBy(count),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.bodyStrong.copyWith(color: colors.textOnMedia),
                  ),
                  Text(
                    l10n.storyReactions(reactions),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: type.caption.copyWith(color: colors.textOnMediaSoft),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
