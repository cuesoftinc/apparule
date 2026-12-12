import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/capture_outline_paths.dart';
import 'package:apparule/src/core/ui/countdown_ring.dart';
import 'package:apparule/src/core/ui/qc_hint_chip.dart';
import 'package:apparule/src/core/utils/capture_pose.dart';
import 'package:material_ui/material_ui.dart';

/// The capture guide states: searching (outline pulses gently, MI-12) /
/// ready (camera live, dashed outline, "Ready to Capture") / aligned (outline
/// turns green, "Ready to Capture") / countdown (CountdownRing slot) /
/// qc-hint (QCHintChip slot, first-failure-only).
enum CaptureGuide { searching, ready, aligned, countdown, qcHint }

/// CaptureOverlay — the guide drawn over the camera viewport, after the
/// Figma `Art · Camera View` (27:331): an unscrimmed viewport on a rounded
/// hairline card, four 24 px corner marks in the secondary text colour, a
/// dashed accent body outline and a neutral Guide Pill at the top ("Fit your
/// whole body in the outline"). Ready, aligned and the countdown add the green
/// "Ready to Capture" Ready Chip at the bottom (aligned and the countdown
/// drop the pill); aligned turns the outline solid green and the countdown
/// shows the ring.
/// `pose` swaps the silhouette and the pill copy (side: the right-profile
/// outline, "Turn your right side to the camera"). The silhouette is traced
/// from the model of the person's body choice (head to feet, a constant gap
/// outside it), placed by fractions of the viewport so it scales with it.
class CaptureOverlay extends StatelessWidget {
  const CaptureOverlay({
    required this.guide,
    this.pose = CapturePose.front,
    this.body = CaptureBody.neutral,
    this.countdown = CountdownCount.three,
    this.qcCode,
    this.tooDark = false,
    this.child,
    this.expand = false,
    this.card = false,
    super.key,
  });

  final CaptureGuide guide;

  /// Picks the silhouette and the pill copy (and the QC chip's
  /// pose-contextual `arms_position` copy).
  final CapturePose pose;

  /// Whose silhouette the guide traces: the person's body choice.
  final CaptureBody body;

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

  /// The view is too dark to measure: the bottom pill asks for better light
  /// in place of "Ready to Capture".
  final bool tooDark;

  /// The camera viewport (preview/photo); fills the frame behind the
  /// guide.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;

    final aligned = guide == CaptureGuide.aligned;
    final ready =
        aligned ||
        guide == CaptureGuide.ready ||
        guide == CaptureGuide.countdown;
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
        // Full-body outline placed by viewport fractions (Figma Capture
        // Guide); dashed accent while searching, solid green when aligned
        // (MI-12).
        Positioned.fill(
          child: _PulsingSilhouette(
            pose: pose,
            body: body,
            pulsing: guide == CaptureGuide.searching,
            color: aligned ? colors.stateFits : colors.accentDefault,
            dashed: !aligned,
          ),
        ),
        // Below the over-media bar and clear of the notch (Alignment y =
        // 2 * 0.175 - 1).
        if (guide == CaptureGuide.searching || guide == CaptureGuide.ready)
          Align(
            alignment: card ? Alignment.topCenter : const Alignment(0, -0.65),
            child: Padding(
              padding: EdgeInsetsDirectional.only(
                start: AppSpaceTokens.s16,
                end: AppSpaceTokens.s16,
                top: card ? AppSpaceTokens.s8 : 0,
              ),
              child: AppBadge(
                label: pose == CapturePose.side
                    ? context.l10n.measureHintNotSideProfile
                    : context.l10n.measureOverlayFitBody,
              ),
            ),
          ),
        if (tooDark)
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              // Centred like the Ready chip on the same line; the width stays
              // clear of the corner marks and the flip chip, scaling down if
              // a translation runs long.
              padding: const EdgeInsets.only(bottom: AppSpaceTokens.s16),
              child: SizedBox(
                height: 24,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 160),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Semantics(
                      label: context.l10n.measureLightTooDarkA11y,
                      excludeSemantics: true,
                      child: AppBadge(
                        label: context.l10n.measureLightTooDark,
                        kind: AppBadgeKind.tight,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          )
        else if (ready)
          Align(
            alignment: Alignment.bottomCenter,
            child: Padding(
              padding: const EdgeInsets.only(bottom: AppSpaceTokens.s16),
              child: AppBadge(
                label: context.l10n.measureOverlayReady,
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
    required this.body,
    required this.pulsing,
    required this.color,
    required this.dashed,
  });

  final CapturePose pose;
  final CaptureBody body;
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
      // Alpha rides the stroke color (not an Opacity layer).
      builder: (context, _) => CustomPaint(
        painter: _SilhouettePainter(
          pose: widget.pose,
          body: widget.body,
          color: widget.color.withValues(
            alpha: widget.pulsing ? 0.7 + 0.3 * _controller.value : 0.8,
          ),
          dashed: widget.dashed,
        ),
      ),
    );
  }
}

/// The capture guide outline: the traced silhouette of the person's body,
/// 2 px stroke, 6/5 dash when not aligned, sized by the viewport's height
/// fractions and centred across it.
class _SilhouettePainter extends CustomPainter {
  const _SilhouettePainter({
    required this.pose,
    required this.body,
    required this.color,
    required this.dashed,
  });

  final CapturePose pose;
  final CaptureBody body;
  final Color color;
  final bool dashed;

  static final Map<(CaptureBody, CapturePose), Path> _paths =
      <(CaptureBody, CapturePose), Path>{};

  @override
  void paint(Canvas canvas, Size size) {
    final outline = captureOutlineOf(body, pose);
    final rect = captureOutlineRect(size, outline);
    final scale = rect.height / outline.box.height;

    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeJoin = StrokeJoin.round;

    final path = _paths
        .putIfAbsent((body, pose), () => captureOutlinePath(outline.data))
        .transform(Matrix4.diagonal3Values(scale, scale, 1).storage)
        .shift(rect.topLeft);
    canvas.drawPath(dashed ? _dashPath(path) : path, paint);
  }

  /// 6 on / 5 off dash along the path.
  Path _dashPath(Path source) {
    const dash = 6.0;
    const gap = 5.0;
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
      oldDelegate.body != body ||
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
