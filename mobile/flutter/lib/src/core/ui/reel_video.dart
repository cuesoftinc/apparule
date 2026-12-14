import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/video/reduced_data.dart';
import 'package:apparule/src/core/video/reel_playback_arbiter.dart';
import 'package:apparule/src/core/video/reel_video_controller.dart';
import 'package:apparule/src/core/video/reel_video_pool.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// ReelVideo — the one video surface behind the Reels tab, the feed Reel
/// card and the video story. The poster shows until the first frame, then
/// the clip fades in. [play] says the clip is on screen and should run;
/// the part then plays muted unless [muted] is off, and loops when [loop].
/// [paused] holds a playing clip (a press and hold), and so does a passing
/// interruption (Control Center, a call: the app is inactive). The player is
/// let go when the clip is off screen (its route or tab is covered), another
/// video outranks it, or [play] ends: it is parked in the [ReelVideoPool],
/// paused where it stopped, so coming back resumes it without loading the
/// clip again. In the background every player is disposed. The next Reel's
/// player comes ready from the pool. Only one video plays at a time. Under
/// reduced motion, or the platform's reduced-data setting (Low Data Mode,
/// Data Saver; never Low Power Mode), nothing autoplays: the poster shows
/// with a play glyph, a line under it says which setting holds it, and a tap
/// starts it. A signed playlist URL expires: past [staleAt], a clip that has
/// no player open asks [onRefresh] for a fresh URL before it opens one (the
/// app coming back from the background, a card scrolled to long after its
/// list was read), and a player that fails to load asks once too. Only when
/// that brings nothing does the poster show its retry pill.
class ReelVideo extends ConsumerStatefulWidget {
  const ReelVideo({
    required this.poster,
    this.url,
    this.play = false,
    this.paused = false,
    this.muted = true,
    this.loop = true,
    this.priority = 1,
    this.onProgress,
    this.onBuffering,
    this.playLabel,
    this.retryLabel,
    this.staleAt,
    this.onRefresh,
    super.key,
  });

  final ImageProvider<Object> poster;

  /// The HLS manifest or video file; null shows the poster alone.
  final String? url;
  final bool play;
  final bool paused;
  final bool muted;
  final bool loop;

  /// Who wins when several videos want to play: the highest priority.
  final double priority;

  /// 0 to 1 along the clip while it plays; null when no clip is running.
  final ValueChanged<double?>? onProgress;

  /// The clip should be playing but is waiting for its first frame or for
  /// more data.
  final ValueChanged<bool>? onBuffering;
  final String? playLabel;
  final String? retryLabel;

  /// When [url] stops being trusted: a signed URL expires after it.
  final DateTime? staleAt;

  /// Reads the clip again for a fresh [url]; the owner rebuilds this part
  /// with it. Called when [url] is stale or failed to load.
  final Future<void> Function()? onRefresh;

  @override
  ConsumerState<ReelVideo> createState() => _ReelVideoState();
}

class _ReelVideoState extends ConsumerState<ReelVideo>
    with WidgetsBindingObserver {
  final Object _token = Object();
  late final ReelPlaybackArbiter _arbiter = ref.read(
    reelPlaybackArbiterProvider,
  );

  /// Read in initState: dispose parks the player and may not read providers.
  late final ReelVideoPool _pool;
  ReelVideoController? _controller;
  PooledVideo? _video;
  Uri? _url;
  bool _failed = false;

  /// In the foreground and active.
  bool _resumed = true;

  /// In the background (hidden, paused or detached): nothing is kept.
  bool _background = false;
  bool _tickers = true;
  bool _reduceMotion = false;
  bool _userStarted = false;
  bool _wantsPlay = false;
  bool _needsTap = false;

  /// Why the clip waits for a tap: Reduce Motion, else reduced data.
  bool _heldByMotion = false;
  bool _queued = false;
  bool _buffering = false;

  /// A fresh URL is being read; the poster holds meanwhile.
  bool _refreshing = false;

  /// The URL a fresh one was last asked for: once per URL, so a read that
  /// brings the same URL back never loops.
  String? _refreshedFor;

  bool get _hasUrl => widget.url != null && widget.url!.isNotEmpty;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _arbiter.addListener(_schedule);
    _pool = ref.read(reelVideoPoolProvider);
    ref.listenManual(reducedDataProvider, (_, _) => _schedule());
    _lifecycle(WidgetsBinding.instance.lifecycleState);
  }

  void _lifecycle(AppLifecycleState? state) {
    _resumed = state == null || state == AppLifecycleState.resumed;
    _background =
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _tickers = TickerMode.valuesOf(context).enabled;
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    _schedule();
  }

  @override
  void didUpdateWidget(ReelVideo old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) {
      _release(notify: false);
      _failed = false;
    }
    _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycle(state);
    // No frames run in the background, so the player is let go at once; an
    // inactive app (a call, Control Center) only pauses it, and resumes.
    if (mounted) _reconcile();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _arbiter
      ..removeListener(_schedule)
      ..release(_token);
    _release(notify: false);
    super.dispose();
  }

  /// Changes to the player and the claim happen after the frame, never in
  /// the middle of a build. A frame is asked for: a post-frame callback alone
  /// waits for one, and when the feed has stopped scrolling (another video
  /// won the claim, the app came back) nothing else would draw it, so the
  /// video would not start until the next touch.
  void _schedule() {
    if (_queued || !mounted) return;
    _queued = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        _queued = false;
        if (mounted) _reconcile();
      })
      ..ensureVisualUpdate();
  }

  void _reconcile() {
    final visible = !_background && _tickers && _hasUrl && !_failed;
    final reducedData = ref.read(reducedDataProvider);
    final autoplay = (!_reduceMotion && !reducedData) || _userStarted;
    final wants = visible && widget.play;
    final needsTap = _hasUrl && !_failed && widget.play && !autoplay;
    if (wants && autoplay) {
      _arbiter.claim(_token, widget.priority);
    } else {
      _arbiter.release(_token);
    }
    final plays = wants && autoplay && _arbiter.isWinner(_token);
    _wantsPlay = plays && !widget.paused && _resumed;
    if (plays) {
      if (_controller == null && _stale) {
        _refresh();
      } else if (!_refreshing) {
        _ensure();
      }
    } else {
      _release(park: !_background);
    }
    _apply();
    _updateWaiting();
    if (_controller == null) widget.onProgress?.call(null);
    if (needsTap != _needsTap || _reduceMotion != _heldByMotion) {
      setState(() {
        _needsTap = needsTap;
        _heldByMotion = _reduceMotion;
      });
    }
  }

  bool get _stale {
    final at = widget.staleAt;
    return widget.onRefresh != null &&
        at != null &&
        _refreshedFor != widget.url &&
        !DateTime.now().isBefore(at) &&
        !_pool.holds(widget.url!);
  }

  /// Asks the owner for a fresh URL; a new one arrives as a new `url`, and
  /// either way the clip is reconciled again once the read is done.
  void _refresh() {
    if (_refreshing) return;
    _refreshedFor = widget.url;
    _refreshing = true;
    unawaited(
      Future<void>.sync(
        widget.onRefresh!,
      ).then((_) {}, onError: (Object _) {}).whenComplete(() {
        _refreshing = false;
        _schedule();
      }),
    );
  }

  void _ensure() {
    if (_controller != null) return;
    final Uri url;
    try {
      url = Uri.parse(widget.url!);
    } on FormatException {
      setState(() => _failed = true);
      return;
    }
    final video = _pool.acquire(url);
    final c = video.controller;
    _video = video;
    _url = url;
    _controller = c..addListener(_onValue);
    unawaited(_start(video));
  }

  Future<void> _start(PooledVideo video) async {
    final c = video.controller;
    try {
      await video.ready;
      if (_controller != c) return;
      await c.setLooping(looping: widget.loop);
      if (_controller != c) return;
      // A clip that plays once (a story) starts over when it comes back; a
      // looping one resumes where it was parked.
      if (!widget.loop && c.value.position > Duration.zero) {
        await c.seekTo(Duration.zero);
        if (_controller != c) return;
      }
      _apply();
      _updateWaiting();
      if (mounted) setState(() {});
    } on Object {
      if (_controller == c) _fail();
    }
  }

  void _apply() {
    final c = _controller;
    if (c == null || !c.value.initialized) return;
    unawaited(c.setVolume(widget.muted ? 0 : 1));
    if (_wantsPlay && !c.value.playing) {
      unawaited(c.play());
    } else if (!_wantsPlay && c.value.playing) {
      unawaited(c.pause());
    }
  }

  void _onValue() {
    final c = _controller;
    if (c == null || !mounted) return;
    final v = c.value;
    if (v.hasError) {
      _fail();
      return;
    }
    if (v.initialized) widget.onProgress?.call(v.progress);
    _updateWaiting();
    setState(() {});
  }

  /// Waiting means it should be playing and has no frame or no data; the
  /// poster stays up, with no spinner.
  void _updateWaiting() {
    final v = _controller?.value;
    final waiting =
        v != null &&
        _wantsPlay &&
        !_failed &&
        (v.buffering || !v.initialized || !v.firstFrame);
    if (waiting == _buffering) return;
    _buffering = waiting;
    widget.onBuffering?.call(waiting);
  }

  void _fail() {
    _release(park: false);
    if (!mounted) return;
    // An expired URL fails like any other: read the clip again once first.
    if (widget.onRefresh != null && _hasUrl && _refreshedFor != widget.url) {
      _refresh();
      return;
    }
    setState(() => _failed = true);
  }

  /// Lets the player go: parked in the pool when [park] and it opened
  /// cleanly, so a return resumes it; otherwise disposed.
  void _release({bool notify = true, bool park = true}) {
    final c = _controller;
    if (c == null) return;
    final video = _video!;
    final url = _url!;
    _controller = null;
    _video = null;
    _url = null;
    c.removeListener(_onValue);
    if (park && c.value.initialized && !c.value.hasError) {
      _pool.park(url, video);
    } else {
      unawaited(Future<void>.microtask(c.dispose));
    }
    if (_buffering) {
      _buffering = false;
      if (notify) widget.onBuffering?.call(false);
    }
    if (notify) widget.onProgress?.call(null);
  }

  void _retry() {
    _refreshedFor = null;
    setState(() => _failed = false);
    _schedule();
  }

  void _startByTap() {
    _userStarted = true;
    _schedule();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final c = _controller;
    final v = c?.value;
    final showVideo =
        c != null && v!.initialized && v.firstFrame && v.size != Size.zero;
    final duration = _reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 160);
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Image(
          image: widget.poster,
          fit: BoxFit.cover,
          excludeFromSemantics: true,
          // A Reel still processing may have no poster yet: the ground shows.
          errorBuilder: (_, _, _) => const SizedBox.shrink(),
        ),
        if (c != null && v!.initialized && v.size != Size.zero)
          AnimatedOpacity(
            opacity: showVideo ? 1 : 0,
            duration: duration,
            child: ClipRect(
              child: FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: v.size.width,
                  height: v.size.height,
                  child: c.buildView(),
                ),
              ),
            ),
          ),
        if (_failed)
          Center(
            child: AppTapArea(
              onPressed: _retry,
              radius: BorderRadius.circular(context.appRadii.full),
              semanticLabel: widget.retryLabel ?? context.l10n.reelsVideoRetry,
              builder: (context, state) => Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpaceTokens.s16,
                  vertical: AppSpaceTokens.s8,
                ),
                decoration: BoxDecoration(
                  color: colors.glassPill,
                  borderRadius: BorderRadius.circular(context.appRadii.full),
                  border: Border.all(color: colors.glassRim),
                ),
                child: Text(
                  widget.retryLabel ?? context.l10n.reelsVideoRetry,
                  style: context.appType.label.copyWith(
                    color: colors.textOnMedia,
                  ),
                ),
              ),
            ),
          )
        else if (_needsTap)
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                AppTapArea(
                  onPressed: _startByTap,
                  radius: BorderRadius.circular(context.appRadii.full),
                  semanticLabel:
                      widget.playLabel ?? context.l10n.reelsVideoPlay,
                  builder: (context, state) => Container(
                    width: 64,
                    height: 64,
                    decoration: BoxDecoration(
                      color: colors.glassPill,
                      shape: BoxShape.circle,
                      border: Border.all(color: colors.glassRim),
                    ),
                    child: Icon(
                      AppIcons.play,
                      size: AppIconTokens.lg,
                      color: colors.textOnMedia,
                    ),
                  ),
                ),
                const SizedBox(height: AppSpaceTokens.s8),
                // Why it did not start on its own, so a held clip never
                // reads as a broken one.
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpaceTokens.s12,
                    vertical: AppSpaceTokens.s4,
                  ),
                  decoration: BoxDecoration(
                    color: colors.glassPill,
                    borderRadius: BorderRadius.circular(context.appRadii.full),
                  ),
                  child: Text(
                    _heldByMotion
                        ? context.l10n.reelsVideoHeldMotion
                        : context.l10n.reelsVideoHeldData,
                    textAlign: TextAlign.center,
                    style: context.appType.caption.copyWith(
                      color: colors.textOnMedia,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
