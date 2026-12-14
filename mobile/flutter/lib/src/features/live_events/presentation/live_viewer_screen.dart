import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_composer.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/broadcast_parts.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/floating_composer_host.dart';
import 'package:apparule/src/core/ui/focus_photo.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/live_badge.dart';
import 'package:apparule/src/core/ui/live_chat_parts.dart';
import 'package:apparule/src/core/ui/look_tag_chip.dart';
import 'package:apparule/src/core/ui/media_overlay.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/themed_system_bars.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/viewer_count_chip.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/feed/presentation/social_sheets.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/data/live_scale_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/domain/live_scale.dart';
import 'package:apparule/src/features/live_events/presentation/live_format.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/live_scale_widgets.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/live_events/presentation/live_video.dart';
import 'package:apparule/src/features/live_events/presentation/live_wide_pages.dart';
import 'package:apparule/src/features/live_events/presentation/runways_screen.dart';
import 'package:apparule/src/features/press/presentation/press_access_panel.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/realtime/data/realtime_client.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:apparule/src/routing/leave_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Live Viewer (Figma 419:8198 and its Ended, Loading, Empty, Error and No
/// Access frames): the live picture full bleed, the host, the Live badge and
/// the viewer count over it, the reaction rail, the chat and the composer.
/// A stream that has not started shows when it will; an ended one says so and
/// offers the way back; a stream that cannot be read says why.
class LiveViewerScreen extends ConsumerStatefulWidget {
  const LiveViewerScreen({required this.id, super.key});

  final String id;

  @override
  ConsumerState<LiveViewerScreen> createState() => _LiveViewerScreenState();
}

class _Floating {
  _Floating(this.id, this.kind);

  final int id;
  final LiveReactionKind kind;
}

class _LiveViewerScreenState extends ConsumerState<LiveViewerScreen> {
  static const int _shownComments = 4;

  final TextEditingController _composer = TextEditingController();
  LiveStream? _stream;
  List<LiveComment> _comments = const <LiveComment>[];

  /// Comments the viewer sent that the server has not answered yet.
  List<LiveComment> _pending = const <LiveComment>[];
  int _pendingSequence = 0;
  Object? _error;
  bool _loading = true;
  bool _ended = false;
  bool _playerFailed = false;
  bool _playing = false;
  bool _reminded = false;
  bool _polling = false;
  int _reads = 0;
  DateTime _commentsAt = DateTime.fromMillisecondsSinceEpoch(0);
  Timer? _timer;
  void Function()? _detach;
  void Function()? _leaveRoom;
  StreamSubscription<RealtimeFrame>? _rtFrames;
  StreamSubscription<bool>? _rtStatus;
  Map<String, int> _seen = const <String, int>{};
  final List<_Floating> _floating = <_Floating>[];
  int _floatId = 0;

  /// The signed-in account: no Report on the viewer's own stream or lines.
  String? _self;

  /// Commenters blocked from this room: their lines stay out even if a read
  /// that was already on its way still carries them.
  final Set<String> _blockedHere = <String>{};

  @override
  void initState() {
    super.initState();
    unawaited(_load());
    unawaited(_loadSelf());
    final client = ref.read(realtimeClientProvider);
    _detach = client.attach();
    _leaveRoom = client.joinRoom(widget.id);
    // A ping reads the room at once; the timer is the fallback while the
    // socket is down and a slow safety read while it is up.
    _rtFrames = client.frames.listen((frame) {
      if (frame.liveId == widget.id && liveRoomPings.contains(frame.type)) {
        unawaited(_read());
      }
    });
    _rtStatus = client.status.listen((_) => _arm());
  }

  Future<void> _loadSelf() async {
    try {
      final self = (await ref.read(signedInViewerProvider.future)).username;
      if (mounted) setState(() => _self = self);
    } on Object {
      return;
    }
  }

  bool _reportable(LiveComment c) => !c.isHost && c.author != _self;

  @override
  void dispose() {
    _timer?.cancel();
    unawaited(_rtFrames?.cancel());
    unawaited(_rtStatus?.cancel());
    _leaveRoom?.call();
    _detach?.call();
    _composer.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    await _read(first: true);
    if (!mounted) return;
    _arm();
  }

  void _arm() {
    _timer?.cancel();
    _timer = null;
    if (_ended || !mounted) return;
    var every = ref.read(liveRoomPollProvider);
    if (every <= Duration.zero) return;
    const safety = Duration(seconds: 60);
    if (ref.read(realtimeClientProvider).connected && every < safety) {
      every = safety;
    }
    _timer = Timer.periodic(every, (_) => unawaited(_read()));
  }

  Future<void> _read({bool first = false}) async {
    if (_polling) return;
    _polling = true;
    try {
      final repo = ref.read(liveRepositoryProvider);
      final stream = await repo.stream(widget.id);
      final live = stream.state == LiveState.live;
      // A crowded room asks clients to read the chat less often.
      final pollMs = _stream?.load.pollCommentsMs ?? 0;
      final due =
          first ||
          pollMs <= 3000 ||
          DateTime.now().difference(_commentsAt).inMilliseconds >= pollMs - 500;
      final comments = due && (live || first && !_endedState(stream))
          ? await repo.comments(widget.id)
          : _comments;
      if (due) _commentsAt = DateTime.now();
      if (live && (_reads += 1) % 3 == 0) {
        ref.invalidate(liveLooksProvider(widget.id));
      }
      if (!mounted) return;
      final newHearts = _newReactions(stream);
      setState(() {
        _stream = stream;
        _comments = <LiveComment>[
          for (final c in comments)
            if (!_blockedHere.contains(c.author)) c,
        ];
        _loading = false;
        _error = null;
        _ended = _endedState(stream);
        newHearts.forEach(_spawn);
      });
      if (_ended) _timer?.cancel();
    } on Object catch (error) {
      if (!mounted) return;
      if (_isEnded(error)) {
        setState(() {
          _loading = false;
          _ended = true;
          _error = null;
        });
        _timer?.cancel();
      } else if (first || _stream == null) {
        setState(() {
          _loading = false;
          _error = error;
        });
        _timer?.cancel();
      }
    } finally {
      _polling = false;
    }
  }

  bool _endedState(LiveStream s) =>
      s.state == LiveState.ended || s.state == LiveState.replay;

  bool _isEnded(Object error) =>
      error is ApiFailure &&
      (error.status == 410 || error.code == 'live_ended');

  /// The reactions other people sent since the last read, a few at most.
  List<LiveReactionKind> _newReactions(LiveStream stream) {
    final out = <LiveReactionKind>[];
    for (final kind in LiveReactionKind.values) {
      final now = stream.reactions[kind.name] ?? 0;
      final before = _seen[kind.name] ?? now;
      for (var i = 0; i < (now - before).clamp(0, 3); i++) {
        out.add(kind);
      }
    }
    _seen = Map<String, int>.of(stream.reactions);
    return out;
  }

  void _spawn(LiveReactionKind kind) {
    final entry = _Floating(_floatId++, kind);
    _floating.add(entry);
    Timer(LiveReaction.life, () {
      if (mounted) setState(() => _floating.remove(entry));
    });
  }

  /// The comment shows and the composer clears at once; the text returns
  /// and the row leaves if the send fails.
  Future<void> _send(String text) async {
    final id = widget.id;
    final viewer = ref.read(signedInViewerProvider).value;
    final local = LiveComment(
      id: 'pending-${++_pendingSequence}',
      author: viewer?.username ?? '',
      avatarAsset: viewer?.avatarUrl ?? '',
      text: text,
      at: DateTime.now(),
    );
    setState(() => _pending = <LiveComment>[..._pending, local]);
    _composer.clear();
    final ok = await runAction(
      context,
      () async {
        final comment = await ref
            .read(liveRepositoryProvider)
            .sendComment(id, text);
        if (mounted) {
          setState(() {
            _pending = <LiveComment>[
              for (final c in _pending)
                if (c.id != local.id) c,
            ];
            if (!_comments.any((c) => c.id == comment.id)) {
              _comments = <LiveComment>[..._comments, comment];
            }
          });
        }
      },
      rollback: () {
        if (!mounted) return;
        setState(() {
          _pending = <LiveComment>[
            for (final c in _pending)
              if (c.id != local.id) c,
          ];
          if (_composer.text.isEmpty) _composer.text = text;
        });
      },
    );
    if (!ok && mounted && _composer.text.isEmpty) _composer.text = text;
  }

  void _react(LiveReactionKind kind) {
    setState(() => _spawn(kind));
    unawaited(
      ref
          .read(liveRepositoryProvider)
          .react(widget.id, kind.name)
          .catchError((Object _) {}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final error = _error;
    if (error is LiveTicketRequired) {
      // The wall sells the stream itself, so its ticket reads as an online
      // one: where this app sells no paid online ticket (iOS) it offers no
      // way to get one unless the event has a free tier, and an unread event
      // counts as paid.
      final eventId = error.eventId;
      final sells =
          canBuyOnlineEventTickets ||
          sellsEventTicket(
            online: true,
            priceMinor: eventId == null
                ? 1
                : ref
                          .watch(eventDetailProvider(eventId))
                          .value
                          ?.ticketing
                          ?.fromMinor ??
                      1,
          );
      return LivePage(
        title: l10n.liveViewerTitle,
        body: Column(
          children: <Widget>[
            Expanded(
              child: sells
                  ? LiveStateView.noAccess(
                      title: l10n.liveTicketTitle,
                      body: l10n.liveTicketBody(error.title),
                      actionLabel: l10n.liveTicketGet,
                      onAction: () => unawaited(
                        eventId == null
                            ? const EventsRoute().push<void>(context)
                            : EventRoute(id: eventId).push<void>(context),
                      ),
                    )
                  : LiveStateView.noAccess(
                      title: l10n.liveTicketTitle,
                      body: l10n.liveTicketHoldersBody(error.title),
                    ),
            ),
            PressAccessPanel(
              streamId: widget.id,
              onJoin: () => unawaited(_load()),
            ),
          ],
        ),
      );
    }
    if (error != null) {
      return LivePage(
        title: l10n.liveViewerTitle,
        body: isNotFound(error) || isNoAccess(error)
            ? LiveStateView.noAccess(
                title: l10n.liveViewerNoAccessTitle,
                body: l10n.liveViewerNoAccessBody,
                actionLabel: l10n.liveViewerBack,
                onAction: () =>
                    unawaited(const RunwaysRoute().push<void>(context)),
              )
            : LiveLoadFailed(
                title: l10n.liveViewerErrorTitle,
                onRetry: () => unawaited(_load()),
              ),
      );
    }
    final stream = _stream;
    if (!_loading &&
        stream != null &&
        stream.state == LiveState.upcoming &&
        LiveLayout.wide(context)) {
      return LiveGatePage(
        title: l10n.liveViewerTitle,
        media: FocusPhoto(
          image: livePicture(stream.posterAsset, width: ImageWidth.screen),
        ),
        heading: l10n.liveViewerNotLiveTitle(stream.hostName),
        body: _reminded
            ? l10n.liveViewerReminded
            : stream.startsAt == null
            ? l10n.liveViewerNotLiveBodyNoTime
            : l10n.liveViewerNotLiveBody(
                l10n.miscLiveDayAt(
                  liveDay(stream.startsAt!),
                  liveTime(stream.startsAt!),
                ),
              ),
        actionLabel: stream.eventId == null || _reminded
            ? null
            : l10n.liveViewerRemind,
        onAction: stream.eventId == null || _reminded
            ? null
            : () => unawaited(_remind(stream.eventId!)),
      );
    }
    if (!_loading && stream != null && stream.state == LiveState.upcoming) {
      return LivePage(
        title: l10n.liveViewerTitle,
        body: LiveStateView.empty(
          icon: AppIcons.radio,
          title: l10n.liveViewerNotLiveTitle(stream.hostName),
          body: _reminded
              ? l10n.liveViewerReminded
              : stream.startsAt == null
              ? l10n.liveViewerNotLiveBodyNoTime
              : l10n.liveViewerNotLiveBody(
                  l10n.miscLiveDayAt(
                    liveDay(stream.startsAt!),
                    liveTime(stream.startsAt!),
                  ),
                ),
          actionLabel: stream.eventId == null ? null : l10n.liveViewerRemind,
          onAction: stream.eventId == null || _reminded
              ? null
              : () => unawaited(_remind(stream.eventId!)),
        ),
      );
    }
    return _stage(context, stream);
  }

  /// The chat takes comments unless the host turned it off or the room is so
  /// full that it is closed.
  bool _chatOpen(LiveStream? stream) =>
      (stream?.commentsEnabled ?? true) &&
      (stream?.load.chat ?? LiveChatMode.open) != LiveChatMode.closed;

  String _composerHint(AppLocalizations l10n, LiveStream? stream) {
    if (!(stream?.commentsEnabled ?? true)) return l10n.liveViewerCommentsOff;
    return switch (stream?.load.chat ?? LiveChatMode.open) {
      LiveChatMode.closed => l10n.liveLoadChatClosedHint,
      LiveChatMode.followers => l10n.liveLoadChatFollowersHint,
      LiveChatMode.open => l10n.liveViewerComment,
    };
  }

  Future<void> _remind(String eventId) async {
    final ok = await runAction(
      context,
      () => ref.read(eventRepositoryProvider).rsvp(eventId, Rsvp.interested),
    );
    if (ok && mounted) setState(() => _reminded = true);
  }

  Widget _stage(BuildContext context, LiveStream? stream) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final ended = _ended;
    final video = ref.watch(liveVideoBuilderProvider);
    final poster = stream == null
        ? null
        : livePicture(stream.posterAsset, width: ImageWidth.screen);
    final all = <LiveComment>[..._comments, ..._pending];
    final shown = all.length > _shownComments
        ? all.sublist(all.length - _shownComments)
        : all;
    final connecting =
        _loading ||
        (!ended &&
            stream != null &&
            !_playing &&
            !_playerFailed &&
            stream.manifestUrl != null);
    if (LiveLayout.wide(context)) {
      return _wideStage(context, stream, connecting: connecting);
    }
    final stage = Stack(
      fit: StackFit.expand,
      children: <Widget>[
        if (stream != null && !_loading)
          if (!ended && stream.manifestUrl != null)
            video(
              context,
              url: stream.manifestUrl!,
              poster: poster,
              onError: () {
                if (mounted) setState(() => _playerFailed = true);
              },
              onPlaying: () {
                if (mounted) setState(() => _playing = true);
              },
            )
          else
            AppPhoto(image: poster),
        const Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: 140,
          child: MediaOverlay(kind: MediaOverlayKind.fadeTop),
        ),
        const Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: 360,
          child: MediaOverlay(kind: MediaOverlayKind.fadeBottom),
        ),
        SafeArea(
          child: Padding(
            padding: EdgeInsets.fromLTRB(
              AppSpaceTokens.s16,
              AppSpaceTokens.s8,
              AppSpaceTokens.s16,
              ended ? AppSpaceTokens.s16 : 0,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                _header(context, stream),
                const Spacer(),
                if (_loading || connecting || _playerFailed || ended)
                  Padding(
                    padding: const EdgeInsets.only(bottom: AppSpaceTokens.s12),
                    child: StreamStatusBanner(
                      kind: ended
                          ? StreamStatusKind.ended
                          : _playerFailed
                          ? StreamStatusKind.reconnecting
                          : StreamStatusKind.connecting,
                      label: ended
                          ? l10n.liveViewerEnded
                          : _playerFailed
                          ? l10n.liveViewerReconnecting
                          : l10n.liveViewerConnecting,
                    ),
                  ),
                if (ended)
                  Button(
                    label: l10n.liveViewerBack,
                    expand: true,
                    onPressed: () =>
                        unawaited(const RunwaysRoute().push<void>(context)),
                  )
                else ...<Widget>[
                  if (stream != null && stream.load.crowded)
                    LiveLoadNotice(load: stream.load),
                  if (stream != null)
                    LiveLookRail(
                      streamId: stream.id,
                      fallback: stream.lookPostId == null
                          ? null
                          : _LookChip(postId: stream.lookPostId!),
                    ),
                  _chat(context, shown),
                ],
              ],
            ),
          ),
        ),
        if (!ended && !_loading)
          PositionedDirectional(
            end: AppSpaceTokens.s16,
            bottom: 150,
            child: Column(
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                for (final kind in LiveReactionKind.values)
                  LiveReaction(kind: kind, onPressed: () => _react(kind)),
              ],
            ),
          ),
        for (final f in _floating)
          PositionedDirectional(
            key: ValueKey<int>(f.id),
            end: AppSpaceTokens.s16,
            bottom: 150 + (f.id % 3) * 52.0,
            child: IgnorePointer(
              child: LiveReaction(kind: f.kind, floating: true),
            ),
          ),
      ],
    );
    return MediaSystemBars(
      child: Scaffold(
        backgroundColor: colors.bgImmersive,
        resizeToAvoidBottomInset: false,
        body: ended
            ? stage
            : FloatingComposerHost(
                body: stage,
                bar: _loading
                    ? const _ComposerSkeleton()
                    : _composerBar(context, stream),
              ),
      ),
    );
  }

  Widget _composerBar(BuildContext context, LiveStream? stream) {
    final l10n = context.l10n;
    final open = _chatOpen(stream);
    return AppComposer(
      variant: AppComposerVariant.onMedia,
      controller: _composer,
      state: open ? AppComposerState.empty : AppComposerState.disabled,
      hint: _composerHint(l10n, stream),
      sendLabel: l10n.sendToSend,
      onSend: (text) => unawaited(_send(text)),
      trailing: <Widget>[
        AppComposerAction(
          icon: AppIcons.heart,
          label: l10n.liveViewerHeart,
          onPressed: () => _react(LiveReactionKind.heart),
        ),
      ],
    );
  }

  /// The live across the iPad window: the clip as a 9:16 card beside the
  /// host, the whole chat and the composer in landscape; full bleed with
  /// the chat and the composer at the readable measure in portrait.
  Widget _wideStage(
    BuildContext context,
    LiveStream? stream, {
    required bool connecting,
  }) {
    final l10n = context.l10n;
    final ended = _ended;
    final video = ref.watch(liveVideoBuilderProvider);
    final poster = stream == null
        ? null
        : livePicture(stream.posterAsset, width: ImageWidth.screen);
    final all = <LiveComment>[..._comments, ..._pending];
    final shown = all.length > _shownComments
        ? all.sublist(all.length - _shownComments)
        : all;
    final media = stream == null || _loading
        ? const SizedBox.shrink()
        : !ended && stream.manifestUrl != null
        ? video(
            context,
            url: stream.manifestUrl!,
            poster: poster,
            onError: () {
              if (mounted) setState(() => _playerFailed = true);
            },
            onPlaying: () {
              if (mounted) setState(() => _playing = true);
            },
          )
        : AppPhoto(image: poster);
    final showBanner = _loading || connecting || _playerFailed || ended;
    void back() => unawaited(const RunwaysRoute().push<void>(context));
    final landscape = AdaptiveMetrics.isLandscape(MediaQuery.sizeOf(context));
    final foot = ended
        ? LiveButtonBox(
            child: Button(
              label: l10n.liveViewerBack,
              expand: true,
              onPressed: back,
            ),
          )
        : _loading
        ? const _ComposerSkeleton()
        : _composerBar(context, stream);
    return LiveStage(
      media: media,
      top: _header(context, stream),
      feed: ended ? const SizedBox.shrink() : _chat(context, shown),
      paneFeed: ended ? const SizedBox.shrink() : _chatList(context),
      foot: foot,
      above: !ended && stream != null
          ? Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                LiveLoadNotice(load: stream.load),
                LiveLookRail(
                  streamId: stream.id,
                  fallback: stream.lookPostId == null
                      ? null
                      : _LookChip(postId: stream.lookPostId!),
                ),
              ],
            )
          : null,
      endedPane: ended
          ? _EndedPane(
              current: widget.id,
              copy: LiveGateCopy(
                heading: l10n.liveViewerEnded,
                body: stream == null || stream.title.isEmpty
                    ? null
                    : stream.title,
                actionLabel: l10n.liveViewerBack,
                onAction: back,
                onMedia: true,
              ),
            )
          : null,
      // The landscape pane says a finished live has ended; the card keeps
      // only the clip.
      banner: showBanner && !(ended && landscape)
          ? StreamStatusBanner(
              kind: ended
                  ? StreamStatusKind.ended
                  : _playerFailed
                  ? StreamStatusKind.reconnecting
                  : StreamStatusKind.connecting,
              label: ended
                  ? l10n.liveViewerEnded
                  : _playerFailed
                  ? l10n.liveViewerReconnecting
                  : l10n.liveViewerConnecting,
            )
          : null,
      reactions: ended || _loading
          ? null
          : Column(
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                for (final kind in LiveReactionKind.values)
                  LiveReaction(kind: kind, onPressed: () => _react(kind)),
              ],
            ),
      floating: <({int id, Widget child})>[
        for (final f in _floating)
          (id: f.id, child: LiveReaction(kind: f.kind, floating: true)),
      ],
    );
  }

  /// The whole chat in the landscape pane, the newest at the foot.
  Widget _chatList(BuildContext context) {
    if (_loading) {
      return const Align(
        alignment: AlignmentDirectional.bottomStart,
        child: _ChatSkeleton(),
      );
    }
    if (_comments.isEmpty && _pending.isEmpty) {
      return Align(
        alignment: AlignmentDirectional.bottomStart,
        child: Text(
          context.l10n.liveViewerEmpty,
          style: context.appType.body.copyWith(
            color: context.appColors.textOnMediaSoft,
          ),
        ),
      );
    }
    final newest = <LiveComment>[..._comments, ..._pending].reversed.toList();
    return ListView.separated(
      reverse: true,
      padding: EdgeInsets.zero,
      itemCount: newest.length,
      separatorBuilder: (context, _) =>
          const SizedBox(height: AppSpaceTokens.s12),
      itemBuilder: (context, i) {
        final c = newest[i];
        // Long press reports another viewer's comment, as on the phone
        // (D81); the host's lines and the viewer's own offer nothing.
        return GestureDetector(
          key: ValueKey<String>(c.id),
          behavior: HitTestBehavior.opaque,
          onLongPress: _reportable(c) ? () => unawaited(_reportLine(c)) : null,
          child: Semantics(
            onLongPressHint: _reportable(c)
                ? context.l10n.reportSheetTitleComment
                : null,
            child: LiveCommentRow(
              name: c.author,
              image: livePicture(c.avatarAsset, width: ImageWidth.avatar),
              text: c.text,
              pressVerified: c.pressVerified,
              buyerVerified: c.buyerVerified,
              onPressVerified: () => unawaited(
                PressProfileRoute(username: c.author).push<void>(context),
              ),
              kind: c.isHost ? LiveCommentKind.host : LiveCommentKind.comment,
            ),
          ),
        );
      },
    );
  }

  Widget _header(BuildContext context, LiveStream? stream) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    if (stream == null) {
      return Row(
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          const Skeleton.block(width: 32, height: 32, round: true),
          const Skeleton.block(width: 110, height: 28, radius: 8),
          const Spacer(),
          _closeButton(context),
        ],
      );
    }
    // At large text the live badge and the viewer count do not fit beside
    // the host and the buttons: they take a line of their own under them.
    final large = MediaQuery.textScalerOf(context).scale(1) > 1.25;
    final pills = <Widget>[
      if (_ended)
        LiveBadge(kind: LiveBadgeKind.replay, label: l10n.liveViewerReplay)
      else
        const LiveBadge(),
      const SizedBox(width: AppSpaceTokens.s8),
      ViewerCountChip(count: formatCount(stream.watching)),
    ];
    final top = Row(
      children: <Widget>[
        Avatar(
          name: stream.hostName,
          size: AvatarSize.s32,
          image: livePicture(stream.hostAvatarAsset, width: ImageWidth.avatar),
        ),
        const SizedBox(width: AppSpaceTokens.s8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                stream.hostName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.label.copyWith(color: colors.textOnMedia),
              ),
              Text(
                stream.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.caption.copyWith(color: colors.textOnMediaSoft),
              ),
            ],
          ),
        ),
        if (!large) ...<Widget>[
          const SizedBox(width: AppSpaceTokens.s8),
          ...pills,
        ],
        if (ref.watch(signedInViewerProvider).value?.username != stream.host)
          _reportButton(context, stream),
        _closeButton(context),
      ],
    );
    if (!large) return top;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpaceTokens.s8,
      children: <Widget>[
        top,
        Row(children: pills),
      ],
    );
  }

  // A blocked host's stream leaves with the room, as after a direct block.
  Future<void> _reportStream(LiveStream stream) async {
    final blocked = await showReportSheet(
      context,
      ReportSubject(ReportSubjectKind.live, stream.id),
      blockUsername: stream.host,
      blockName: stream.hostName,
    );
    if (blocked && mounted) leaveScreen(context);
  }

  // A blocked commenter's lines leave the chat at once; the next read comes
  // from the server, which no longer lists them.
  Future<void> _reportLine(LiveComment line) async {
    final blocked = await reportComment(
      context,
      id: line.id,
      author: line.author,
      live: true,
    );
    if (!blocked || !mounted) return;
    setState(() {
      _blockedHere.add(line.author);
      _comments = <LiveComment>[
        for (final c in _comments)
          if (c.author != line.author) c,
      ];
    });
    unawaited(_read());
  }

  Widget _reportButton(BuildContext context, LiveStream stream) =>
      AppHeaderButton(
        icon: AppIcons.more,
        onMedia: true,
        onPressed: () => unawaited(_reportStream(stream)),
        semanticLabel: context.l10n.reportMoreLabel,
      );

  Widget _closeButton(BuildContext context) => AppCloseButton(
    onPressed: () => leaveScreen(context),
    semanticLabel: context.l10n.liveViewerClose,
  );

  Widget _chat(BuildContext context, List<LiveComment> shown) {
    final l10n = context.l10n;
    if (_loading) {
      return const _ChatSkeleton();
    }
    if (shown.isEmpty) {
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(end: 72),
          child: Text(
            l10n.liveViewerEmpty,
            style: context.appType.body.copyWith(
              color: context.appColors.textOnMediaSoft,
            ),
          ),
        ),
      );
    }
    // The newest lines stay in view; at large text the list scrolls inside
    // a third of the screen instead of pushing the composer off it.
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.34,
      ),
      child: SingleChildScrollView(
        reverse: true,
        child: Padding(
          padding: const EdgeInsetsDirectional.only(end: 56),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: AppSpaceTokens.s8,
            children: <Widget>[
              for (final c in shown)
                // Long press reports another viewer's comment, as on a post
                // (D81); the host's lines and the viewer's own offer nothing.
                GestureDetector(
                  key: ValueKey<String>(c.id),
                  behavior: HitTestBehavior.opaque,
                  onLongPress: _reportable(c)
                      ? () => unawaited(_reportLine(c))
                      : null,
                  child: Semantics(
                    onLongPressHint: _reportable(c)
                        ? l10n.reportSheetTitleComment
                        : null,
                    child: LiveCommentRow(
                      name: c.author,
                      image: livePicture(
                        c.avatarAsset,
                        width: ImageWidth.avatar,
                      ),
                      text: c.text,
                      pressVerified: c.pressVerified,
                      buyerVerified: c.buyerVerified,
                      onPressVerified: () => unawaited(
                        PressProfileRoute(
                          username: c.author,
                        ).push<void>(context),
                      ),
                      kind: c.isHost
                          ? LiveCommentKind.host
                          : LiveCommentKind.comment,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The chat while the stream loads: the look rail's chip and comment rows in
/// the chat's own spacing and end inset.
class _ChatSkeleton extends StatelessWidget {
  const _ChatSkeleton();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsetsDirectional.only(end: 56),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: AppSpaceTokens.s8,
      children: <Widget>[
        Skeleton.block(width: 140, height: 32, radius: 16),
        _SkeletonComment(),
        _SkeletonComment(),
        _SkeletonComment(),
      ],
    ),
  );
}

/// One comment row while it loads: the 24 px avatar, the name line over the
/// text line, in the row's 4 px padding.
class _SkeletonComment extends StatelessWidget {
  const _SkeletonComment();

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: AppSpaceTokens.s4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          const Skeleton.block(width: 24, height: 24, round: true),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              SkeletonText(style: type.label, width: 80),
              SkeletonText(style: type.body, width: 220),
            ],
          ),
        ],
      ),
    );
  }
}

/// The composer while the stream loads: the one 52 px pill the loaded
/// composer is, its heart inside it.
class _ComposerSkeleton extends StatelessWidget {
  const _ComposerSkeleton();

  @override
  Widget build(BuildContext context) => const Skeleton.block(
    width: double.infinity,
    height: AppLayoutTokens.composerHeight,
    radius: AppLayoutTokens.composerHeight / 2,
  );
}

/// The look the host pinned: its name and price over the stream; it opens the
/// Look Sheet.
class _LookChip extends ConsumerWidget {
  const _LookChip({required this.postId});

  final String postId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = ref.watch(lookProvider(postId)).value;
    if (look == null) return const SizedBox.shrink();
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Padding(
        padding: const EdgeInsets.only(bottom: AppSpaceTokens.s8),
        child: LookTagChip(
          label: lookLabel(look),
          onPressed: () => unawaited(
            showLookSheet(context, postId: postId, title: look.caption),
          ),
        ),
      ),
    );
  }
}

/// The landscape pane of a finished live: that it has ended, then the
/// runways live now and coming up (the Runways tiles), so the pane leads on
/// to the next show; the copy alone, centred, while there are none.
class _EndedPane extends ConsumerWidget {
  const _EndedPane({required this.current, required this.copy});

  final String current;
  final Widget copy;

  /// The most rows of tiles the pane shows.
  static const int _rows = 2;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final data = ref.watch(runwaysProvider).value;
    final next = <LiveStream>[
      if (data != null)
        for (final state in <LiveState>[LiveState.live, LiveState.upcoming])
          for (final s in data.items.of(state))
            if (s.id != current) s,
    ];
    if (next.isEmpty) return Center(child: copy);
    final colors = context.appColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        const SizedBox(height: AppSpaceTokens.s32),
        copy,
        const SizedBox(height: AppSpaceTokens.s32),
        Padding(
          padding: const EdgeInsets.only(bottom: AppSpaceTokens.s12),
          child: Semantics(
            header: true,
            child: Text(
              context.l10n.runwaysTitle,
              style: context.appType.heading.copyWith(
                color: colors.textOnMedia,
              ),
            ),
          ),
        ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) {
              final across = LiveLayout.columns(
                box.maxWidth,
                min: LiveLayout.minTile,
                gap: LiveLayout.tileGap,
                least: 2,
                most: 4,
              );
              final width = LiveLayout.cell(
                box.maxWidth,
                across,
                gap: LiveLayout.tileGap,
              );
              return SingleChildScrollView(
                child: Wrap(
                  spacing: LiveLayout.tileGap,
                  runSpacing: LiveLayout.tileGap,
                  children: <Widget>[
                    for (final s in next.take(across * _rows))
                      RunwayStreamTile(stream: s, width: width),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}
