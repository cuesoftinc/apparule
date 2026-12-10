import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/media_pill.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/video/reel_video_controller.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The bundled silent clip behind the Runway Walk page.
const String runwayClipAsset = 'assets/onboarding/runway.mp4';

/// The clip's length until the player reports its own.
const Duration runwayClipLength = Duration(seconds: 10);

/// Seconds as the pill's clock: 0:03, 1:07.
String runwayClock(Duration time) {
  final seconds = time.inSeconds < 0 ? 0 : time.inSeconds;
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}

/// The Runway Walk page's picture: the still, then the real clip over it
/// once a frame is drawn, and the Media Pill as its controls (play and
/// pause, a track that scrubs, the clock). The clip plays muted and looped
/// while [active] (this page is the one on screen), the app is in the
/// foreground and the route is showing; under reduced motion it stays on the
/// still until Play is pressed. The player is released with the widget. If
/// the clip cannot play, the pill shrinks to its label alone.
class RunwayVideo extends ConsumerStatefulWidget {
  const RunwayVideo({
    required this.poster,
    required this.alignment,
    required this.active,
    super.key,
  });

  final ImageProvider<Object> poster;
  final AlignmentGeometry alignment;
  final bool active;

  @override
  ConsumerState<RunwayVideo> createState() => _RunwayVideoState();
}

class _RunwayVideoState extends ConsumerState<RunwayVideo>
    with WidgetsBindingObserver {
  static const Duration _step = Duration(seconds: 1);

  ReelVideoController? _controller;
  bool _failed = false;
  bool _resumed = true;
  bool _tickers = true;
  bool _reduceMotion = false;
  bool _userStarted = false;
  bool _userPaused = false;
  bool _wants = false;
  Duration? _pendingSeek;
  Duration? _scrubbing;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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
  void didUpdateWidget(RunwayVideo old) {
    super.didUpdateWidget(old);
    _schedule();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    if (mounted) _reconcile();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _release();
    super.dispose();
  }

  void _schedule() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (mounted) _reconcile();
    });
  }

  bool get _playing => _controller?.value.playing ?? false;

  /// Plays when the viewer can see it and has not paused it; pauses at once
  /// when they cannot.
  void _reconcile() {
    _wants =
        widget.active &&
        _resumed &&
        _tickers &&
        !_failed &&
        !_userPaused &&
        (!_reduceMotion || _userStarted);
    final c = _controller;
    if (_wants) {
      if (c == null) {
        _open();
      } else if (c.value.initialized && !c.value.playing) {
        unawaited(c.play());
      }
    } else if (c != null && c.value.playing) {
      unawaited(c.pause());
    }
  }

  void _open() {
    final c = ref.read(reelVideoControllerFactoryProvider)(
      Uri.parse('asset:///$runwayClipAsset'),
    );
    _controller = c..addListener(_onValue);
    unawaited(_start(c));
  }

  Future<void> _start(ReelVideoController c) async {
    try {
      await c.initialize();
      if (_controller != c) return;
      await c.setLooping(looping: true);
      await c.setVolume(0);
      if (_controller != c) return;
      final seek = _pendingSeek;
      if (seek != null) {
        _pendingSeek = null;
        await c.seekTo(seek);
      }
      if (_controller == c && _wants) await c.play();
    } on Object {
      if (_controller == c) _fail();
    }
  }

  void _onValue() {
    final c = _controller;
    if (c == null || !mounted) return;
    if (c.value.hasError) {
      _fail();
      return;
    }
    setState(() {});
  }

  void _fail() {
    _release();
    if (mounted) setState(() => _failed = true);
  }

  void _release() {
    final c = _controller;
    if (c == null) return;
    _controller = null;
    c.removeListener(_onValue);
    unawaited(Future<void>.microtask(c.dispose));
  }

  void _toggle() {
    if (_playing) {
      _userPaused = true;
    } else {
      _userPaused = false;
      _userStarted = true;
    }
    _reconcile();
    setState(() {});
  }

  Duration get _length {
    final reported = _controller?.value.duration ?? Duration.zero;
    return reported > Duration.zero ? reported : runwayClipLength;
  }

  /// Moves the clip to [position]; a scrub before anything loaded loads the
  /// clip, lands on the spot and plays from there.
  void _seek(Duration position) {
    final length = _length;
    final target = position < Duration.zero
        ? Duration.zero
        : position > length
        ? length
        : position;
    final c = _controller;
    if (c != null && c.value.initialized) {
      unawaited(c.seekTo(target));
    } else {
      _pendingSeek = target;
      _userStarted = true;
      _userPaused = false;
      _reconcile();
    }
    setState(() {});
  }

  void _seekToFraction(double fraction) {
    final length = _length;
    final target = Duration(
      milliseconds: (length.inMilliseconds * fraction.clamp(0, 1)).round(),
    );
    _scrubbing = target;
    _seek(target);
  }

  Duration get _position =>
      _scrubbing ??
      _pendingSeek ??
      _controller?.value.position ??
      Duration.zero;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final c = _controller;
    final v = c?.value;
    final showVideo =
        c != null && v!.initialized && v.firstFrame && v.size != Size.zero;
    final fade = context.reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 160);
    final playing = v?.playing ?? false;
    final length = _length;
    final position = _position;
    final fraction = length.inMilliseconds == 0
        ? 0.0
        : (position.inMilliseconds / length.inMilliseconds).clamp(0.0, 1.0);

    final pill = _failed
        ? AppMediaPill(label: l10n.onboardingRunwayBadge)
        : AppMediaPill(
            label: l10n.onboardingRunwayBadge,
            icon: playing ? AppIcons.pause : AppIcons.play,
            onPressed: _toggle,
            semanticLabel: playing
                ? l10n.onboardingRunwayPause
                : l10n.onboardingRunwayPlay,
            trailing: _RunwayScrub(
              fraction: fraction,
              label: l10n.onboardingRunwaySeek,
              clock: '${runwayClock(position)} / ${runwayClock(length)}',
              clockAfterStep:
                  '${runwayClock(position + _step < length ? position + _step : length)} / ${runwayClock(length)}',
              clockBeforeStep:
                  '${runwayClock(position > _step ? position - _step : Duration.zero)} / ${runwayClock(length)}',
              onSeek: _seekToFraction,
              onSeekEnd: () => setState(() => _scrubbing = null),
              onStep: (delta) => _seek((v?.position ?? _position) + delta),
              step: _step,
              trackColor: AppMediaPill.rim,
              fillColor: colors.textOnMedia,
              ringColor: colors.focusRing,
            ),
          );

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        Image(
          image: widget.poster,
          fit: BoxFit.cover,
          alignment: widget.alignment,
          excludeFromSemantics: true,
        ),
        if (c != null && v!.initialized && v.size != Size.zero)
          AnimatedOpacity(
            opacity: showVideo ? 1 : 0,
            duration: fade,
            child: ClipRect(
              child: FittedBox(
                fit: BoxFit.cover,
                alignment: widget.alignment,
                child: SizedBox(
                  width: v.size.width,
                  height: v.size.height,
                  child: c.buildView(),
                ),
              ),
            ),
          ),
        PositionedDirectional(
          start: AppSpaceTokens.s16,
          bottom: AppSpaceTokens.s16,
          child: pill,
        ),
      ],
    );
  }
}

/// The pill's track and clock: a 56 px track on a taller hit area, a thumb,
/// drag and tap to seek, arrow keys and the screen reader's increase and
/// decrease to step.
class _RunwayScrub extends StatefulWidget {
  const _RunwayScrub({
    required this.fraction,
    required this.label,
    required this.clock,
    required this.clockAfterStep,
    required this.clockBeforeStep,
    required this.onSeek,
    required this.onSeekEnd,
    required this.onStep,
    required this.step,
    required this.trackColor,
    required this.fillColor,
    required this.ringColor,
  });

  final double fraction;
  final String label;
  final String clock;
  final String clockAfterStep;
  final String clockBeforeStep;
  final ValueChanged<double> onSeek;
  final VoidCallback onSeekEnd;
  final ValueChanged<Duration> onStep;
  final Duration step;
  final Color trackColor;
  final Color fillColor;
  final Color ringColor;

  static const double trackWidth = 56;
  static const double trackHeight = 4;
  static const double thumb = 10;
  static const double slop = 8;

  @override
  State<_RunwayScrub> createState() => _RunwayScrubState();
}

class _RunwayScrubState extends State<_RunwayScrub> {
  bool _focused = false;

  void _at(double dx) =>
      widget.onSeek((dx - _RunwayScrub.slop) / _RunwayScrub.trackWidth);

  KeyEventResult _key(FocusNode node, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowUp) {
      widget.onStep(widget.step);
    } else if (key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowDown) {
      widget.onStep(-widget.step);
    } else if (key == LogicalKeyboardKey.home) {
      widget.onSeek(0);
    } else if (key == LogicalKeyboardKey.end) {
      widget.onSeek(1);
    } else {
      return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final type = context.appType;
    final colors = context.appColors;
    final radii = context.appRadii;
    const width = _RunwayScrub.trackWidth;
    return Row(
      mainAxisSize: MainAxisSize.min,
      spacing: AppSpaceTokens.s6,
      children: <Widget>[
        Semantics(
          slider: true,
          label: widget.label,
          value: widget.clock,
          increasedValue: widget.clockAfterStep,
          decreasedValue: widget.clockBeforeStep,
          onIncrease: () => widget.onStep(widget.step),
          onDecrease: () => widget.onStep(-widget.step),
          child: Focus(
            onKeyEvent: _key,
            onFocusChange: (focused) => setState(() => _focused = focused),
            child: MouseRegion(
              cursor: SystemMouseCursors.click,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: (d) => _at(d.localPosition.dx),
                onTapUp: (_) => widget.onSeekEnd(),
                onTapCancel: widget.onSeekEnd,
                onHorizontalDragStart: (d) => _at(d.localPosition.dx),
                onHorizontalDragUpdate: (d) => _at(d.localPosition.dx),
                onHorizontalDragEnd: (_) => widget.onSeekEnd(),
                onHorizontalDragCancel: widget.onSeekEnd,
                child: SizedBox(
                  width: width + 2 * _RunwayScrub.slop,
                  height: 28,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(radii.full),
                      border: _focused
                          ? Border.all(color: widget.ringColor, width: 2)
                          : null,
                    ),
                    child: Center(
                      child: SizedBox(
                        width: width,
                        height: _RunwayScrub.thumb,
                        child: Stack(
                          alignment: AlignmentDirectional.centerStart,
                          clipBehavior: Clip.none,
                          children: <Widget>[
                            Container(
                              height: _RunwayScrub.trackHeight,
                              decoration: BoxDecoration(
                                color: widget.trackColor,
                                borderRadius: BorderRadius.circular(radii.full),
                              ),
                            ),
                            Container(
                              width: width * widget.fraction,
                              height: _RunwayScrub.trackHeight,
                              decoration: BoxDecoration(
                                color: widget.fillColor,
                                borderRadius: BorderRadius.circular(radii.full),
                              ),
                            ),
                            PositionedDirectional(
                              start:
                                  width * widget.fraction -
                                  _RunwayScrub.thumb / AppSpaceTokens.s2,
                              child: Container(
                                width: _RunwayScrub.thumb,
                                height: _RunwayScrub.thumb,
                                decoration: BoxDecoration(
                                  color: widget.fillColor,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        ExcludeSemantics(
          child: Text(
            widget.clock,
            maxLines: 1,
            style: type.label.copyWith(
              color: colors.textOnMedia,
              fontFeatures: const <FontFeature>[FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}
