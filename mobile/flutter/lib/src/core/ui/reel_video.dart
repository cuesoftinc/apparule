import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/gradient_refresh_spinner.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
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
/// [paused] holds a playing clip (a press and hold). The player is released
/// when the clip is off screen (its route or tab is covered), the app goes
/// to the background, another video outranks it, or [play] ends; the next
/// Reel's player comes ready from the [ReelVideoPool]. Only one video plays
/// at a time. Under reduced motion nothing autoplays: the poster shows with a
/// play glyph and a tap starts it. A player that fails shows the poster
/// with a retry pill.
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

  @override
  ConsumerState<ReelVideo> createState() => _ReelVideoState();
}

class _ReelVideoState extends ConsumerState<ReelVideo>
    with WidgetsBindingObserver {
  final Object _token = Object();
  late final ReelPlaybackArbiter _arbiter = ref.read(
    reelPlaybackArbiterProvider,
  );
  ReelVideoController? _controller;
  bool _failed = false;
  bool _resumed = true;
  bool _tickers = true;
  bool _reduceMotion = false;
  bool _userStarted = false;
  bool _wantsPlay = false;
  bool _needsTap = false;
  bool _queued = false;
  bool _buffering = false;
  bool _spinner = false;
  Timer? _spinnerTimer;

  bool get _hasUrl => widget.url != null && widget.url!.isNotEmpty;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _arbiter.addListener(_schedule);
    _resumed =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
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
    _resumed = state == AppLifecycleState.resumed;
    // No frames run in the background, so the player is let go at once.
    if (mounted) _reconcile();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _arbiter
      ..removeListener(_schedule)
      ..release(_token);
    _release(notify: false);
    _spinnerTimer?.cancel();
    super.dispose();
  }

  /// Changes to the player and the claim happen after the frame, never in
  /// the middle of a build.
  void _schedule() {
    if (_queued || !mounted) return;
    _queued = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (mounted) _reconcile();
    });
  }

  void _reconcile() {
    final visible = _resumed && _tickers && _hasUrl && !_failed;
    final autoplay = !_reduceMotion || _userStarted;
    final wants = visible && widget.play;
    final needsTap = _hasUrl && !_failed && widget.play && !autoplay;
    if (wants && autoplay) {
      _arbiter.claim(_token, widget.priority);
    } else {
      _arbiter.release(_token);
    }
    final plays = wants && autoplay && _arbiter.isWinner(_token);
    _wantsPlay = plays && !widget.paused;
    if (plays) {
      _ensure();
    } else {
      _release();
    }
    _apply();
    _updateWaiting();
    if (_controller == null) widget.onProgress?.call(null);
    if (needsTap != _needsTap) setState(() => _needsTap = needsTap);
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
    final video = ref.read(reelVideoPoolProvider).acquire(url);
    final c = video.controller;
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
  /// spinner only shows once the wait passes 300 ms.
  void _updateWaiting() {
    final v = _controller?.value;
    final waiting =
        v != null &&
        _wantsPlay &&
        !_failed &&
        (v.buffering || !v.initialized || !v.firstFrame);
    if (waiting == _buffering) return;
    _buffering = waiting;
    _spinnerTimer?.cancel();
    if (waiting) {
      _spinnerTimer = Timer(const Duration(milliseconds: 300), () {
        if (mounted && _buffering) setState(() => _spinner = true);
      });
    } else {
      _spinner = false;
    }
    widget.onBuffering?.call(waiting);
  }

  void _fail() {
    _release();
    if (!mounted) return;
    setState(() => _failed = true);
  }

  void _release({bool notify = true}) {
    final c = _controller;
    if (c == null) return;
    _controller = null;
    c.removeListener(_onValue);
    unawaited(Future<void>.microtask(c.dispose));
    _spinnerTimer?.cancel();
    _spinner = false;
    if (_buffering) {
      _buffering = false;
      if (notify) widget.onBuffering?.call(false);
    }
    if (notify) widget.onProgress?.call(null);
  }

  void _retry() {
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
        if (_spinner)
          const Center(
            child: IgnorePointer(
              child: GradientSpinnerIndicator(progress: 1, spinning: true),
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
            child: AppTapArea(
              onPressed: _startByTap,
              radius: BorderRadius.circular(context.appRadii.full),
              semanticLabel: widget.playLabel ?? context.l10n.reelsVideoPlay,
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
          ),
      ],
    );
  }
}
