import 'dart:async';

import 'package:apparule/src/core/async/run_action.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/broadcast_parts.dart';
import 'package:apparule/src/core/ui/live_badge.dart';
import 'package:apparule/src/core/ui/live_chat_parts.dart';
import 'package:apparule/src/core/ui/media_overlay.dart';
import 'package:apparule/src/core/ui/themed_system_bars.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/viewer_count_chip.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/live_events/data/broadcast_service.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/data/live_scale_repository.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/go_live_launch.dart';
import 'package:apparule/src/features/live_events/presentation/host_live_tools.dart';
import 'package:apparule/src/features/live_events/presentation/live_layout.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:apparule/src/features/live_events/presentation/live_scale_widgets.dart';
import 'package:apparule/src/features/live_events/presentation/live_screen_kit.dart';
import 'package:apparule/src/features/live_events/presentation/live_wide_pages.dart';
import 'package:apparule/src/features/realtime/data/realtime_client.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// Go Live · Broadcast (Figma 419:9048 and its Loading, Empty, Error and No
/// Access frames): the camera full bleed with the Live badge and viewer
/// count, the chat and the reactions viewers send, and the flip, microphone,
/// camera and End controls. The encoder connects first, the stream goes live
/// once the media server sees it, and a lost link is retried in view.
class GoLiveBroadcastScreen extends ConsumerStatefulWidget {
  const GoLiveBroadcastScreen({required this.id, super.key});

  final String id;

  @override
  ConsumerState<GoLiveBroadcastScreen> createState() =>
      _GoLiveBroadcastScreenState();
}

class _Floating {
  _Floating(this.id, this.kind);

  final int id;
  final LiveReactionKind kind;
}

class _GoLiveBroadcastScreenState extends ConsumerState<GoLiveBroadcastScreen> {
  static const int _shown = 3;

  late final BroadcastService _broadcast;
  StreamSubscription<BroadcastState>? _watch;
  Timer? _timer;
  BroadcastState _encoder = BroadcastState.idle;
  LiveStream? _stream;
  List<LiveComment> _comments = const <LiveComment>[];
  bool _live = false;
  bool _ending = false;
  bool _denied = false;
  bool _microphone = true;
  bool _camera = true;
  bool _polling = false;
  void Function()? _detach;
  void Function()? _leaveRoom;
  StreamSubscription<RealtimeFrame>? _rtFrames;
  StreamSubscription<bool>? _rtStatus;
  final Set<String> _hidden = <String>{};
  final Set<String> _muted = <String>{};
  Map<String, int> _seen = const <String, int>{};
  final List<_Floating> _floating = <_Floating>[];
  int _floatId = 0;

  @override
  void initState() {
    super.initState();
    _broadcast = ref.read(broadcastServiceProvider);
    _watch = _broadcast.state.listen((s) {
      if (mounted) setState(() => _encoder = s);
    });
    final client = ref.read(realtimeClientProvider);
    _detach = client.attach();
    _leaveRoom = client.joinRoom(widget.id);
    // A ping reads the room at once; the timer is the fallback while the
    // socket is down and a slow safety read while it is up.
    _rtFrames = client.frames.listen((frame) {
      if (frame.liveId == widget.id && liveRoomPings.contains(frame.type)) {
        unawaited(_poll());
      }
    });
    _rtStatus = client.status.listen((_) => _arm());
    unawaited(_begin());
  }

  @override
  void dispose() {
    _timer?.cancel();
    unawaited(_rtFrames?.cancel());
    unawaited(_rtStatus?.cancel());
    _leaveRoom?.call();
    _detach?.call();
    unawaited(_watch?.cancel());
    super.dispose();
  }

  Future<void> _begin() async {
    final repo = ref.read(liveRepositoryProvider);
    try {
      await _broadcast.prepare();
      var ingest = ref.read(broadcastLaunchProvider).take(widget.id);
      for (var i = 0; ingest == null && i < 30 && mounted; i++) {
        ingest = await repo.ingest(widget.id);
        if (ingest == null) {
          await Future<void>.delayed(const Duration(milliseconds: 700));
        }
      }
      if (ingest == null || !mounted) return;
      await _broadcast.start(ingest.publishUrl);
      await _goLive(repo);
      _arm();
    } on Object catch (error) {
      if (mounted && isNoAccess(error)) setState(() => _denied = true);
    }
  }

  void _arm() {
    _timer?.cancel();
    _timer = null;
    if (!_live || _ending || !mounted) return;
    var every = ref.read(liveRoomPollProvider);
    if (every <= Duration.zero) return;
    // Keep the count and chat within a couple of seconds either way.
    const safety = Duration(seconds: 10);
    const fallback = Duration(milliseconds: 1500);
    if (ref.read(realtimeClientProvider).connected) {
      every = safety;
    } else if (every > fallback) {
      every = fallback;
    }
    _timer = Timer.periodic(every, (_) => unawaited(_poll()));
  }

  /// Moves the stream to live once the media server reports the encoder.
  Future<void> _goLive(LiveRepository repo) async {
    for (var i = 0; i < 40 && mounted && !_live; i++) {
      try {
        final stream = await repo.start(widget.id);
        if (mounted) {
          setState(() {
            _stream = stream;
            _live = true;
          });
        }
        return;
      } on Object catch (error) {
        if (error is! ApiFailure || error.code != 'stream_not_ready') rethrow;
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
  }

  Future<void> _poll() async {
    if (_polling || !_live || _ending) return;
    _polling = true;
    try {
      final repo = ref.read(liveRepositoryProvider);
      final stream = await repo.stream(widget.id);
      final comments = await repo.comments(widget.id);
      if (!mounted) return;
      ref.invalidate(liveLooksProvider(widget.id));
      final fresh = _newReactions(stream);
      setState(() {
        _stream = stream;
        _comments = comments;
        fresh.forEach(_spawn);
      });
    } on Object {
      // The next read tries again.
    } finally {
      _polling = false;
    }
  }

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

  /// Asks the host what to do to [comment]; hides it or mutes its author.
  Future<void> _moderate(LiveComment comment) async {
    final action = await showCommentActions(context, comment: comment);
    if (action == null || !mounted) return;
    final l10n = context.l10n;
    final repo = ref.read(liveScaleRepositoryProvider);
    final note = ref.read(hostChatNoteProvider(widget.id).notifier);
    try {
      switch (action) {
        case CommentAction.hide:
          await repo.hideComment(widget.id, comment.id);
          if (mounted) setState(() => _hidden.add(comment.id));
          note.say(l10n.liveHostCommentHidden);
        case CommentAction.mute:
          await repo.muteViewer(widget.id, comment.authorId);
          if (mounted) setState(() => _muted.add(comment.authorId));
          note.say(l10n.liveHostViewerMuted);
      }
    } on Object {
      note.say(l10n.liveHostFailed);
    }
  }

  /// The chat the host sees: what they hid or muted is gone at once.
  List<LiveComment> get _visible => <LiveComment>[
    for (final c in _comments)
      if (!_hidden.contains(c.id) && !_muted.contains(c.authorId)) c,
  ];

  Future<void> _end() async {
    if (_ending) return;
    setState(() => _ending = true);
    _timer?.cancel();
    final repo = ref.read(liveRepositoryProvider);
    try {
      await _broadcast.stop();
      await repo.end(widget.id);
    } on Object {
      // Ending twice is harmless; the summary reads the truth.
    }
    await _broadcast.release();
    if (!mounted) return;
    GoLiveSummaryRoute(id: widget.id).pushReplacement(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final stream = _stream;
    final failed = _encoder == BroadcastState.failed;
    final reconnecting = _encoder == BroadcastState.reconnecting;
    final connecting = !_live && !failed && !_denied;
    final banner = _denied
        ? (StreamStatusKind.ended, l10n.broadcastNoAccess)
        : failed
        ? (StreamStatusKind.reconnecting, l10n.broadcastWeak)
        : reconnecting
        ? (StreamStatusKind.reconnecting, l10n.broadcastReconnecting)
        : connecting
        ? (StreamStatusKind.connecting, l10n.broadcastConnecting)
        : null;
    final visible = _visible;
    final shown = visible.length > _shown
        ? visible.sublist(visible.length - _shown)
        : visible;
    if (LiveLayout.wide(context)) {
      return _wide(
        context,
        banner: banner,
        shown: shown,
        connecting: connecting,
      );
    }
    return MediaSystemBars(
      child: Scaffold(
        backgroundColor: colors.bgImmersive,
        body: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (!_denied && _camera) _broadcast.buildPreview(),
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
              height: 320,
              child: MediaOverlay(kind: MediaOverlayKind.fadeBottom),
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s8,
                  AppSpaceTokens.s16,
                  AppSpaceTokens.s16,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    Row(
                      spacing: AppSpaceTokens.s8,
                      children: <Widget>[
                        const LiveBadge(),
                        ViewerCountChip(
                          count: formatCount(stream?.watching ?? 0),
                        ),
                      ],
                    ),
                    const Spacer(),
                    if (banner != null)
                      Padding(
                        padding: const EdgeInsets.only(
                          bottom: AppSpaceTokens.s12,
                        ),
                        child: StreamStatusBanner(
                          kind: banner.$1,
                          label: banner.$2,
                        ),
                      ),
                    if (_live && shown.isEmpty)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(
                          end: 56,
                          bottom: AppSpaceTokens.s12,
                        ),
                        child: Text(
                          l10n.broadcastEmpty,
                          style: context.appType.body.copyWith(
                            color: colors.textOnMedia,
                          ),
                        ),
                      ),
                    if (shown.isNotEmpty)
                      Padding(
                        padding: const EdgeInsetsDirectional.only(
                          end: 56,
                          bottom: AppSpaceTokens.s12,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: AppSpaceTokens.s8,
                          children: <Widget>[
                            for (final c in shown)
                              LiveCommentRow(
                                key: ValueKey<String>(c.id),
                                onPressed: c.isHost
                                    ? null
                                    : () => unawaited(_moderate(c)),
                                actionLabel: l10n.liveHostCommentActions(
                                  c.author,
                                ),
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
                          ],
                        ),
                      ),
                    if (_live && stream != null)
                      Padding(
                        padding: const EdgeInsets.only(
                          bottom: AppSpaceTokens.s12,
                        ),
                        child: HostRunwayControls(
                          streamId: stream.id,
                          startedAt: stream.startsAt,
                        ),
                      ),
                    BroadcastControlBar(
                      microphoneOn: _microphone,
                      cameraOn: _camera,
                      endLabel: l10n.broadcastEnd,
                      onFlip: () => unawaited(_broadcast.flip()),
                      onMicrophone: () {
                        setState(() => _microphone = !_microphone);
                        unawaited(_broadcast.setMicrophone(on: _microphone));
                      },
                      onCamera: () {
                        setState(() => _camera = !_camera);
                        unawaited(_broadcast.setCamera(on: _camera));
                      },
                      onEnd: _ending || connecting
                          ? null
                          : () => unawaited(
                              runAction(context, _end).then((_) {}),
                            ),
                    ),
                  ],
                ),
              ),
            ),
            if (_live)
              PositionedDirectional(
                end: AppSpaceTokens.s16,
                bottom: 150,
                child: Column(
                  spacing: AppSpaceTokens.s8,
                  children: <Widget>[
                    for (final kind in LiveReactionKind.values)
                      LiveReaction(kind: kind),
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
        ),
      ),
    );
  }

  /// The broadcast across the iPad window: the camera as the 9:16 card the
  /// viewers see beside the count, the whole chat and the controls in
  /// landscape; full bleed with the chat and the controls at the readable
  /// measure in portrait.
  Widget _wide(
    BuildContext context, {
    required (StreamStatusKind, String)? banner,
    required List<LiveComment> shown,
    required bool connecting,
  }) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final stream = _stream;
    Widget comment(LiveComment c) => LiveCommentRow(
      key: ValueKey<String>(c.id),
      name: c.author,
      image: livePicture(c.avatarAsset, width: ImageWidth.avatar),
      text: c.text,
      pressVerified: c.pressVerified,
      buyerVerified: c.buyerVerified,
      onPressVerified: () =>
          unawaited(PressProfileRoute(username: c.author).push<void>(context)),
      onPressed: c.isHost ? null : () => unawaited(_moderate(c)),
      actionLabel: l10n.liveHostCommentActions(c.author),
      kind: c.isHost ? LiveCommentKind.host : LiveCommentKind.comment,
    );
    final empty = Text(
      l10n.broadcastEmpty,
      style: context.appType.body.copyWith(color: colors.textOnMedia),
    );
    final newest = _visible.reversed.toList();
    return LiveStage(
      media: !_denied && _camera
          ? _broadcast.buildPreview()
          : const SizedBox.shrink(),
      top: Row(
        spacing: AppSpaceTokens.s8,
        children: <Widget>[
          const LiveBadge(),
          ViewerCountChip(count: formatCount(stream?.watching ?? 0)),
        ],
      ),
      feed: _live && shown.isEmpty
          ? empty
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpaceTokens.s8,
              children: <Widget>[for (final c in shown) comment(c)],
            ),
      paneFeed: !_live
          ? const SizedBox.shrink()
          : newest.isEmpty
          // No comment yet: the hint stands centred in the chat's room,
          // under its icon, rather than one line at the pane's foot.
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: AppSpaceTokens.s12,
                children: <Widget>[
                  Icon(
                    AppIcons.comment,
                    size: AppIconTokens.xl,
                    color: colors.textOnMediaSoft,
                  ),
                  ConstrainedBox(
                    constraints: const BoxConstraints(
                      maxWidth: AdaptiveMetrics.readableWidth,
                    ),
                    child: Text(
                      l10n.broadcastEmpty,
                      textAlign: TextAlign.center,
                      style: context.appType.body.copyWith(
                        color: colors.textOnMedia,
                      ),
                    ),
                  ),
                ],
              ),
            )
          : ListView.separated(
              reverse: true,
              padding: EdgeInsets.zero,
              itemCount: newest.length,
              separatorBuilder: (context, _) =>
                  const SizedBox(height: AppSpaceTokens.s12),
              itemBuilder: (context, i) => comment(newest[i]),
            ),
      banner: banner == null
          ? null
          : StreamStatusBanner(kind: banner.$1, label: banner.$2),
      above: _live && stream != null
          ? HostRunwayControls(streamId: stream.id, startedAt: stream.startsAt)
          : null,
      foot: BroadcastControlBar(
        microphoneOn: _microphone,
        cameraOn: _camera,
        endLabel: l10n.broadcastEnd,
        onFlip: () => unawaited(_broadcast.flip()),
        onMicrophone: () {
          setState(() => _microphone = !_microphone);
          unawaited(_broadcast.setMicrophone(on: _microphone));
        },
        onCamera: () {
          setState(() => _camera = !_camera);
          unawaited(_broadcast.setCamera(on: _camera));
        },
        onEnd: _ending || connecting
            ? null
            : () => unawaited(runAction(context, _end).then((_) {})),
      ),
      reactions: _live
          ? Column(
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                for (final kind in LiveReactionKind.values)
                  LiveReaction(kind: kind),
              ],
            )
          : null,
      floating: <({int id, Widget child})>[
        for (final f in _floating)
          (id: f.id, child: LiveReaction(kind: f.kind, floating: true)),
      ],
    );
  }
}
