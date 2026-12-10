import 'dart:async' show unawaited;
import 'dart:math' as math;

import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// The splash timeline (Figma Components 450:1887), in milliseconds from the
/// first frame: the a glyph fades and scales in, the ring fades in under it,
/// then one highlight band sweeps both. Every segment uses the app's one
/// standard easing.
const Duration kSplashMarkInStart = Duration.zero;
const Duration kSplashMarkInDuration = Duration(milliseconds: 250);
const Duration kSplashRingStart = Duration(milliseconds: 120);
const Duration kSplashRingDuration = Duration(milliseconds: 300);
const Duration kSplashShimmerStart = Duration(milliseconds: 420);
const Duration kSplashShimmerDuration = Duration(milliseconds: 300);

/// The whole sequence; the mark is settled once it has elapsed.
const Duration kSplashSettled = Duration(milliseconds: 720);

/// The a glyph's scale at the first frame.
const double kSplashStartScale = 0.88;

/// The highlight band's angle.
const double kSplashShimmerDegrees = 20;

// Violet 45 percent lighter, by value (Light and Dark).
const Color _kShimmerLight = AppFixedColors.splashShimmerLight;
const Color _kShimmerDark = AppFixedColors.splashShimmerDark;

/// The splash mark: the Story mark drawn as two layers, the ring and the a, so
/// each can animate on its own. Under Reduce Motion (`disableAnimations`) it is
/// the final mark at once, with no scale, ring fade or shimmer.
class SplashMark extends StatefulWidget {
  const SplashMark({required this.size, super.key});

  /// Rendered width and height.
  final double size;

  @override
  State<SplashMark> createState() => _SplashMarkState();
}

class _SplashMarkState extends State<SplashMark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: kSplashSettled,
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      _controller.value = 1;
    } else if (!_started) {
      _started = true;
      unawaited(_controller.forward());
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// The eased progress of one segment at the controller's [value].
  double _segment(Duration start, Duration length, Curve curve, double value) {
    final total = kSplashSettled.inMilliseconds;
    return Interval(
      start.inMilliseconds / total,
      (start + length).inMilliseconds / total,
      curve: curve,
    ).transform(value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final easing = theme.extension<AppMotion>()!.standardEasing;
    final highlight = theme.brightness == Brightness.dark
        ? _kShimmerDark
        : _kShimmerLight;
    final tint = ColorFilter.mode(colors.accentDefault, BlendMode.srcIn);

    Widget layer(String asset) => SvgPicture.asset(
      asset,
      width: widget.size,
      height: widget.size,
      colorFilter: tint,
    );

    return Semantics(
      label: context.l10n.appTitle,
      image: true,
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: widget.size,
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final value = _controller.value;
            final markIn = _segment(
              kSplashMarkInStart,
              kSplashMarkInDuration,
              easing,
              value,
            );
            final ringIn = _segment(
              kSplashRingStart,
              kSplashRingDuration,
              easing,
              value,
            );
            final sweep = _segment(
              kSplashShimmerStart,
              kSplashShimmerDuration,
              easing,
              value,
            );
            final mark = Stack(
              children: <Widget>[
                Opacity(
                  opacity: ringIn,
                  child: layer('assets/brand/src/mark-ring.svg'),
                ),
                Opacity(
                  opacity: markIn,
                  child: Transform.scale(
                    scale: kSplashStartScale + (1 - kSplashStartScale) * markIn,
                    child: layer('assets/brand/src/mark-a.svg'),
                  ),
                ),
              ],
            );
            if (sweep <= 0 || sweep >= 1) return mark;
            return ShaderMask(
              blendMode: BlendMode.srcATop,
              shaderCallback: (bounds) => LinearGradient(
                colors: <Color>[
                  highlight.withValues(alpha: 0),
                  highlight.withValues(alpha: 0),
                  highlight,
                  highlight.withValues(alpha: 0),
                  highlight.withValues(alpha: 0),
                ],
                stops: const <double>[0, 0.35, 0.5, 0.65, 1],
                transform: _SweepTransform(sweep),
              ).createShader(bounds),
              child: mark,
            );
          },
        ),
      ),
    );
  }
}

/// Slides the gradient band across the mark, tilted by
/// [kSplashShimmerDegrees], as the sweep runs from 0 to 1.
class _SweepTransform extends GradientTransform {
  const _SweepTransform(this.t);

  final double t;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    final dx = (t * 2 - 1) * bounds.width * 0.9;
    final centre = bounds.center;
    return Matrix4.identity()
      ..translateByDouble(centre.dx, centre.dy, 0, 1)
      ..rotateZ(kSplashShimmerDegrees * math.pi / 180)
      ..translateByDouble(dx - centre.dx, -centre.dy, 0, 1);
  }
}
