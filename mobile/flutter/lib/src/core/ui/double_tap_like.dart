import 'dart:async';

import 'package:apparule/src/core/ui/app_haptics.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// DoubleTapLike — the double tap to like gesture over a post's media. A
/// double tap sets the like (never unsets it; [onLike] is only called while
/// [liked] is false) and draws a [HeartBurst] centred on the tap point; a
/// second double tap replays the burst only. A single tap is not claimed, so
/// the media's own taps and swipes keep working. Under Reduce Motion no burst
/// is drawn; the like button's filled heart carries the state. Every double
/// tap fires the light haptic.
class DoubleTapLike extends StatefulWidget {
  const DoubleTapLike({
    required this.child,
    required this.liked,
    required this.onLike,
    this.enabled = true,
    this.onTap,
    super.key,
  });

  final Widget child;

  /// A single tap on the picture (opens the post).
  final VoidCallback? onTap;
  final bool liked;

  /// Sets the like; called once per liking double tap.
  final VoidCallback? onLike;
  final bool enabled;

  @override
  State<DoubleTapLike> createState() => _DoubleTapLikeState();
}

class _Burst {
  _Burst(this.id, this.at, this.tilt);

  final int id;
  final Offset at;
  final double tilt;
}

class _DoubleTapLikeState extends State<DoubleTapLike> {
  static const double _tilt = 0.14;

  final List<_Burst> _bursts = <_Burst>[];
  Offset _down = Offset.zero;
  int _nextId = 0;
  bool _pending = false;
  Timer? _pendingTimer;

  @override
  void didUpdateWidget(DoubleTapLike old) {
    super.didUpdateWidget(old);
    if (old.liked != widget.liked) _clearPending();
  }

  @override
  void dispose() {
    _pendingTimer?.cancel();
    super.dispose();
  }

  void _clearPending() {
    _pendingTimer?.cancel();
    _pending = false;
  }

  void _doubleTap() {
    AppHaptics.light();
    // The like round trip can outlast a quick second double tap, which
    // would otherwise toggle the like back off.
    if (!widget.liked && !_pending && widget.onLike != null) {
      _pending = true;
      _pendingTimer = Timer(const Duration(seconds: 1), _clearPending);
      widget.onLike!();
    }
    if (context.reduceMotion) return;
    final width = context.size?.width ?? 0;
    setState(
      () => _bursts.add(
        _Burst(_nextId++, _down, _down.dx < width / 2 ? -_tilt : _tilt),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      return widget.onTap == null
          ? widget.child
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: widget.onTap,
              child: widget.child,
            );
    }
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: widget.onTap,
      onDoubleTapDown: (details) => _down = details.localPosition,
      onDoubleTap: _doubleTap,
      child: Stack(
        fit: StackFit.passthrough,
        children: <Widget>[
          widget.child,
          for (final burst in _bursts)
            HeartBurst(
              key: ValueKey<int>(burst.id),
              at: burst.at,
              tilt: burst.tilt,
              onDone: () {
                if (mounted) setState(() => _bursts.remove(burst));
              },
            ),
        ],
      ),
    );
  }
}

/// HeartBurst — the 600 ms heart drawn at [at] by [DoubleTapLike]: scales in
/// from 0.2 to a 1.2 overshoot, settles to 1.0, holds, then rises and fades.
/// Apparule's accent heart with a hairline on-media edge; never takes input.
class HeartBurst extends StatefulWidget {
  const HeartBurst({
    required this.at,
    required this.tilt,
    this.onDone,
    this.size = 96,
    super.key,
  });

  static const Duration duration = Duration(milliseconds: 600);

  final Offset at;

  /// Rotation in radians.
  final double tilt;
  final double size;
  final VoidCallback? onDone;

  @override
  State<HeartBurst> createState() => _HeartBurstState();
}

class _HeartBurstState extends State<HeartBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller =
        AnimationController(vsync: this, duration: HeartBurst.duration)
          ..addStatusListener((status) {
            if (status == AnimationStatus.completed) widget.onDone?.call();
          });
    unawaited(_controller.forward());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  static double _segment(double t, double from, double to, Curve curve) =>
      curve.transform(((t - from) / (to - from)).clamp(0.0, 1.0));

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final motion = context.appMotion;
    final enter = motion.standardEasing;
    final leave = motion.exitEasing;
    return PositionedDirectional(
      start: widget.at.dx - widget.size / 2,
      top: widget.at.dy - widget.size / 2,
      width: widget.size,
      height: widget.size,
      child: ExcludeSemantics(
        child: IgnorePointer(
          child: AnimatedBuilder(
            animation: _controller,
            builder: (context, child) {
              final t = _controller.value;
              final scale = t < 0.3
                  ? 0.2 + 1.0 * _segment(t, 0, 0.3, enter)
                  : t < 0.5
                  ? 1.2 - 0.2 * _segment(t, 0.3, 0.5, enter)
                  : t < 0.7
                  ? 1.0
                  : 1.0 + 0.15 * _segment(t, 0.7, 1, leave);
              final opacity = t < 0.12
                  ? _segment(t, 0, 0.12, enter)
                  : t < 0.7
                  ? 1.0
                  : 1.0 - _segment(t, 0.7, 1, leave);
              final rise = t < 0.7 ? 0.0 : -24 * _segment(t, 0.7, 1, leave);
              return Opacity(
                opacity: opacity,
                child: Transform.translate(
                  offset: Offset(0, rise),
                  child: Transform.rotate(
                    angle: widget.tilt,
                    child: Transform.scale(scale: scale, child: child),
                  ),
                ),
              );
            },
            // The on-media hairline: the same filled heart in the media ink,
            // a touch larger, behind the accent one.
            child: Stack(
              alignment: Alignment.center,
              children: <Widget>[
                Icon(
                  AppIcons.heartFilled,
                  size: widget.size,
                  color: colors.textOnMedia,
                ),
                Icon(
                  AppIcons.heartFilled,
                  size: widget.size * 0.94,
                  color: colors.accentDefault,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
