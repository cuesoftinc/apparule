import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:flutter/cupertino.dart' show RefreshIndicatorMode;
import 'package:material_ui/material_ui.dart';

/// The ticks of the spinner Instagram draws on both platforms: soft grey
/// ticks that fill in one by one as the list is pulled, and turn while it
/// loads.
const int tickCount = 8;

/// The pull, in logical pixels, at which the ticks are all in.
const double fullPull = 80;

/// The pull that arms a refresh: six of the eight ticks in.
const double triggerPull = 60;

/// Room the spinner keeps open under the pull while the list reloads.
const double holdExtent = 56;

/// The Android ring: 32 dp across, a hairline stroke.
const double ringSize = 32;

/// How many ticks a pull of [pulled] fills.
int ticksFor(double pulled) =>
    (pulled / fullPull * tickCount).floor().clamp(0, tickCount);

/// The refresh control's `builder`: Instagram's tick spinner on iOS, its thin
/// grey ring on Android.
Widget tickRefreshBuilder(
  BuildContext context,
  RefreshIndicatorMode mode,
  double pulled,
  double triggerDistance,
  double indicatorExtent,
) {
  final spinning =
      mode == RefreshIndicatorMode.refresh || mode == RefreshIndicatorMode.done;
  if (AppPlatform.resolve(context).isIos) {
    return Center(
      child: spinning
          ? const TickSpinner.spinning()
          : TickSpinner.pulled(ticksFor(pulled)),
    );
  }
  return Center(
    child: RingSpinner(
      spinning: spinning,
      progress: (pulled / triggerPull).clamp(0.0, 1.0),
    ),
  );
}

/// Instagram's Android refresh ring: a light grey hairline arc, no disc and no
/// shadow, that sweeps open as the list is pulled and turns while it loads.
class RingSpinner extends StatefulWidget {
  const RingSpinner({
    required this.progress,
    required this.spinning,
    super.key,
  });

  /// The pull toward the trigger, 0 to 1.
  final double progress;
  final bool spinning;

  @override
  State<RingSpinner> createState() => _RingSpinnerState();
}

class _RingSpinnerState extends State<RingSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(RingSpinner old) {
    super.didUpdateWidget(old);
    _sync();
  }

  void _sync() {
    final still = MediaQuery.disableAnimationsOf(context);
    if (widget.spinning && !still) {
      if (!_turn.isAnimating) unawaited(_turn.repeat());
    } else {
      _turn.stop();
    }
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = context.appColors.textSecondary.withValues(alpha: 0.45);
    return SizedBox.square(
      dimension: ringSize,
      child: AnimatedBuilder(
        animation: _turn,
        builder: (context, _) => CustomPaint(
          painter: _RingPainter(
            color: color,
            sweep: widget.spinning ? 0.8 : widget.progress * 0.8,
            turn: _turn.value,
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.color,
    required this.sweep,
    required this.turn,
  });

  final Color color;

  /// The share of the circle drawn, 0 to 1.
  final double sweep;
  final double turn;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 1.5;
    final rect = (Offset.zero & size).deflate(stroke);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color;
    canvas.drawArc(
      rect,
      -math.pi / 2 + turn * 2 * math.pi,
      sweep * 2 * math.pi,
      false,
      paint,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.color != color || old.sweep != sweep || old.turn != turn;
}

class TickSpinner extends StatefulWidget {
  const TickSpinner.pulled(this.filled, {super.key}) : spinning = false;

  const TickSpinner.spinning({super.key}) : filled = tickCount, spinning = true;

  final int filled;
  final bool spinning;

  @override
  State<TickSpinner> createState() => _TickSpinnerState();
}

class _TickSpinnerState extends State<TickSpinner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _turn = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 800),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.disableAnimationsOf(context);
    if (widget.spinning && !still) {
      if (!_turn.isAnimating) unawaited(_turn.repeat());
    } else {
      _turn.stop();
    }
  }

  @override
  void didUpdateWidget(TickSpinner old) {
    super.didUpdateWidget(old);
    didChangeDependencies();
  }

  @override
  void dispose() {
    _turn.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final color = context.appColors.textSecondary;
    return SizedBox.square(
      dimension: 22,
      child: AnimatedBuilder(
        animation: _turn,
        builder: (context, _) => CustomPaint(
          painter: _TickPainter(
            color: color,
            filled: widget.filled,
            spinning: widget.spinning,
            // Whole steps, as the system spinner turns.
            step: (_turn.value * tickCount).floor(),
          ),
        ),
      ),
    );
  }
}

class _TickPainter extends CustomPainter {
  const _TickPainter({
    required this.color,
    required this.filled,
    required this.spinning,
    required this.step,
  });

  final Color color;
  final int filled;
  final bool spinning;
  final int step;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final outer = size.shortestSide / 2;
    final inner = outer * 0.5;
    final paint = Paint()
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < tickCount; i++) {
      final double opacity;
      if (spinning) {
        // The tail fades behind the head.
        final behind = (step - i) % tickCount;
        opacity = 1 - behind / tickCount * 0.8;
      } else {
        opacity = i < filled ? 1 : 0;
      }
      if (opacity <= 0) continue;
      final angle = -math.pi / 2 + i * 2 * math.pi / tickCount;
      final dir = Offset(math.cos(angle), math.sin(angle));
      paint.color = color.withValues(alpha: color.a * opacity);
      canvas.drawLine(center + dir * inner, center + dir * outer, paint);
    }
  }

  @override
  bool shouldRepaint(_TickPainter old) =>
      old.color != color ||
      old.filled != filled ||
      old.spinning != spinning ||
      old.step != step;
}
