import 'dart:async';

import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/countdown_ring.dart';
import 'package:apparule/src/core/ui/qc_hint_chip.dart';
import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:material_ui/material_ui.dart';

/// The capture guide states: searching (outline pulses gently, MI-12) /
/// aligned (outline turns green, "Ready to Capture") / countdown
/// (CountdownRing slot) / qc-hint (QCHintChip slot, first-failure-only).
enum CaptureGuide { searching, aligned, countdown, qcHint }

/// CaptureOverlay — the guide drawn over the camera viewport, after the
/// Figma `Art · Camera View` (27:331): an unscrimmed viewport on a rounded
/// hairline card, four 24 px corner marks in the secondary text colour, a
/// dashed accent body outline and a neutral Guide Pill at the top ("Fit Your
/// Whole Body in the Outline"). Aligned turns the outline solid green and
/// swaps the pill for the green "Ready to Capture" Ready Chip at the bottom;
/// the countdown shows the same chip under the ring.
/// `pose` swaps the silhouette and the pill copy (side: the right-profile
/// outline, "Turn your right side to the camera"). The silhouette keeps its
/// 200 x 300 guide space, drawn at 70% of the viewport height.
class CaptureOverlay extends StatelessWidget {
  const CaptureOverlay({
    required this.guide,
    this.pose = CapturePose.front,
    this.countdown = CountdownCount.three,
    this.qcCode,
    this.child,
    this.expand = false,
    this.card = false,
    super.key,
  });

  final CaptureGuide guide;

  /// Picks the silhouette and the pill copy (and the QC chip's
  /// pose-contextual `arms_position` copy).
  final CapturePose pose;

  /// Full-bleed screen use: fills the parent instead of the 9:16 card and
  /// drops the corner radius and border — the screen IS the viewport.
  final bool expand;

  /// Framed use: fills the parent (a fixed-height camera block) as the
  /// rounded hairline card of the Figma `Art · Camera View`, with the Guide
  /// Pill 7 px from the top.
  final bool card;

  /// `countdown` guide: the current tick.
  final CountdownCount countdown;

  /// `qc-hint` guide: the fail code to surface (first failure only).
  final QcFailCode? qcCode;

  /// The camera viewport (preview/photo); fills the frame behind the
  /// guide.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;

    final aligned = guide == CaptureGuide.aligned;
    final ready = aligned || guide == CaptureGuide.countdown;
    final viewport = Stack(
      fit: StackFit.expand,
      children: <Widget>[
        ColoredBox(color: colors.bgRaised),
        ?child,
        Positioned.fill(
          child: CustomPaint(
            painter: _CornerMarksPainter(color: colors.textSecondary),
          ),
        ),
        // Standing silhouette, 70% of the viewport height; dashed accent
        // while searching, solid green when aligned (MI-12).
        Center(
          child: FractionallySizedBox(
            heightFactor: 0.7,
            child: AspectRatio(
              aspectRatio: 200 / 300,
              child: _PulsingSilhouette(
                pose: pose,
                pulsing: guide == CaptureGuide.searching,
                color: aligned ? colors.stateFits : colors.accentDefault,
                dashed: !aligned,
              ),
            ),
          ),
        ),
        // Below the over-media bar and clear of the notch (Alignment y =
        // 2 * 0.175 - 1).
        if (!ready)
          Align(
            alignment: card ? Alignment.topCenter : const Alignment(0, -0.65),
            child: Padding(
              padding: EdgeInsets.only(
                left: AppSpaceTokens.s16,
                right: AppSpaceTokens.s16,
                top: card ? 7 : 0,
              ),
              child: AppBadge(
                label: pose == CapturePose.side
                    ? 'Turn your right side to the camera'
                    : 'Fit Your Whole Body in the Outline',
              ),
            ),
          ),
        if (ready)
          const Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: EdgeInsets.only(bottom: AppSpaceTokens.s16),
              child: AppBadge(
                label: 'Ready to Capture',
                kind: AppBadgeKind.fitsYou,
              ),
            ),
          ),
        if (guide == CaptureGuide.countdown)
          Center(child: CountdownRing(count: countdown)),
        if (guide == CaptureGuide.qcHint && qcCode != null)
          Positioned(
            left: 16,
            right: 16,
            bottom: 24,
            // Centered regardless of code length.
            child: Center(
              child: QCHintChip(code: qcCode!, pose: pose),
            ),
          ),
      ],
    );

    if (expand) return viewport;
    final radius = BorderRadius.circular(radii.xl);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bgSurface,
        border: Border.all(color: colors.lineHairline),
        borderRadius: radius,
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: card
            ? SizedBox.expand(child: viewport)
            : AspectRatio(aspectRatio: 9 / 16, child: viewport),
      ),
    );
  }
}

/// MI-12: the silhouette pulses gently (2s ease-in-out) while searching;
/// reduced motion holds it at 70% opacity.
class _PulsingSilhouette extends StatefulWidget {
  const _PulsingSilhouette({
    required this.pose,
    required this.pulsing,
    required this.color,
    required this.dashed,
  });

  final CapturePose pose;
  final bool pulsing;
  final Color color;
  final bool dashed;

  @override
  State<_PulsingSilhouette> createState() => _PulsingSilhouetteState();
}

class _PulsingSilhouetteState extends State<_PulsingSilhouette>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 2),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncAnimation();
  }

  @override
  void didUpdateWidget(_PulsingSilhouette oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncAnimation();
  }

  void _syncAnimation() {
    final animate = widget.pulsing && !MediaQuery.disableAnimationsOf(context);
    if (animate && !_controller.isAnimating) {
      unawaited(_controller.repeat(reverse: true));
    } else if (!animate) {
      _controller
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      // Pulse 0.7 -> 1.0; static states hold 0.8 (web `opacity-80`).
      // Alpha rides the stroke color (not an Opacity layer) so the pulse
      // level survives alchemist's blocked-text golden pass.
      builder: (context, _) => CustomPaint(
        painter: _SilhouettePainter(
          pose: widget.pose,
          color: widget.color.withValues(
            alpha: widget.pulsing ? 0.7 + 0.3 * _controller.value : 0.8,
          ),
          dashed: widget.dashed,
        ),
      ),
    );
  }
}

/// The 200×300 guide-space silhouette paths (web sibling's SVG + the
/// 539:2 side variant, MI-12) — 2.5 stroke, 6/6 dash when not aligned.
class _SilhouettePainter extends CustomPainter {
  const _SilhouettePainter({
    required this.pose,
    required this.color,
    required this.dashed,
  });

  final CapturePose pose;
  final Color color;
  final bool dashed;

  @override
  void paint(Canvas canvas, Size size) {
    final scaleX = size.width / 200;
    final scaleY = size.height / 300;
    canvas.scale(scaleX, scaleY);

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.5 / scaleX
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    for (final path in pose == CapturePose.front ? _front() : _side()) {
      canvas.drawPath(dashed ? _dashPath(path) : path, paint);
    }
  }

  /// Front: head circle + torso/arms-out/legs (capture-qc.md arms
  /// clearance).
  static List<Path> _front() {
    final head = Path()
      ..addOval(Rect.fromCircle(center: const Offset(100, 38), radius: 22));
    final body = Path()
      // torso + arms slightly out (capture-qc.md arms clearance)
      ..moveTo(100, 60)
      ..cubicTo(78, 64, 68, 74, 66, 92)
      ..lineTo(46, 148)
      ..moveTo(100, 60)
      ..cubicTo(122, 64, 132, 74, 134, 92)
      ..lineTo(154, 148)
      ..moveTo(72, 88)
      ..cubicTo(72, 120, 76, 142, 80, 160)
      ..lineTo(76, 232)
      ..lineTo(72, 284)
      ..moveTo(128, 88)
      ..cubicTo(128, 120, 124, 142, 120, 160)
      ..lineTo(124, 232)
      ..lineTo(128, 284)
      ..moveTo(80, 160)
      ..cubicTo(92, 168, 108, 168, 120, 160);
    return <Path>[head, body];
  }

  /// Side (539:2): right profile — head slightly forward of the torso
  /// axis, one narrow torso capsule with the near arm hanging inside it,
  /// overlapped legs reading as a single dashed column.
  static List<Path> _side() {
    final head = Path()
      ..addOval(Rect.fromCircle(center: const Offset(102, 38), radius: 22));
    final torso = Path()
      // The foreshortened trunk — a tall capsule (not_side_profile's
      // passing shape: shoulders stacked in depth, not spread in x).
      ..moveTo(100, 62)
      ..cubicTo(112, 62, 118, 72, 118, 88)
      ..lineTo(116, 160)
      ..cubicTo(116, 176, 110, 184, 100, 184)
      ..cubicTo(90, 184, 84, 176, 84, 160)
      ..lineTo(82, 88)
      ..cubicTo(82, 72, 88, 62, 100, 62);
    final arm = Path()
      // The near arm hangs relaxed inside the trunk outline
      // (capture-qc.md side arms rule: wrists within 5% of the hips).
      ..moveTo(100, 78)
      ..lineTo(100, 168);
    final legs = Path()
      // Overlapped legs — two near-vertical lines close together.
      ..moveTo(97, 184)
      ..lineTo(93, 284)
      ..moveTo(103, 184)
      ..lineTo(107, 284);
    return <Path>[head, torso, arm, legs];
  }

  /// 6/6 dash pattern along the path.
  Path _dashPath(Path source) {
    const dash = 6.0;
    const gap = 6.0;
    final dashed = Path();
    for (final metric in source.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = (distance + dash).clamp(0.0, metric.length);
        dashed.addPath(metric.extractPath(distance, end), Offset.zero);
        distance += dash + gap;
      }
    }
    return dashed;
  }

  @override
  bool shouldRepaint(_SilhouettePainter oldDelegate) =>
      oldDelegate.pose != pose ||
      oldDelegate.color != color ||
      oldDelegate.dashed != dashed;
}

/// The viewfinder corner marks (Figma `Art · Camera View`): four 24 px
/// L-shaped marks 14 px in from the corners, 2 px, round caps.
class _CornerMarksPainter extends CustomPainter {
  const _CornerMarksPainter({required this.color});

  final Color color;

  static const double _inset = 14;
  static const double _length = 24;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    const left = _inset;
    const top = _inset;
    final right = size.width - _inset;
    final bottom = size.height - _inset;
    final marks = Path()
      ..moveTo(left, top + _length)
      ..lineTo(left, top)
      ..lineTo(left + _length, top)
      ..moveTo(right - _length, top)
      ..lineTo(right, top)
      ..lineTo(right, top + _length)
      ..moveTo(right, bottom - _length)
      ..lineTo(right, bottom)
      ..lineTo(right - _length, bottom)
      ..moveTo(left + _length, bottom)
      ..lineTo(left, bottom)
      ..lineTo(left, bottom - _length);
    canvas.drawPath(marks, paint);
  }

  @override
  bool shouldRepaint(_CornerMarksPainter oldDelegate) =>
      oldDelegate.color != color;
}
