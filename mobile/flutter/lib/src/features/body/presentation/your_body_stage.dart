import 'dart:math' as math;

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/angle_thumb.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:apparule/src/core/ui/callout.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/photo_slot.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/core/ui/stat.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:material_ui/material_ui.dart';

/// Where each part of the Figma `Art · 3D Stage` sits, in the coordinates
/// inside the stage border (iOS frame 29:297, Android frame 37:553).
class _StageSpec {
  const _StageSpec({
    required this.canvas,
    required this.figure,
    required this.statOrigins,
    required this.leaders,
    required this.thumbOrigins,
    required this.switchOrigin,
    required this.tagLeft,
  });

  final Size canvas;
  final Rect figure;

  /// Bust or chest, waist, hips.
  final List<Offset> statOrigins;
  final List<List<Offset>> leaders;
  final List<Offset> thumbOrigins;
  final Offset switchOrigin;
  final double tagLeft;
}

const _StageSpec _iosSpec = _StageSpec(
  canvas: Size(353, 440),
  figure: Rect.fromLTWH(15, 43, 200, 327),
  statOrigins: <Offset>[
    Offset(231, 91.82),
    Offset(231, 172.38),
    Offset(231, 232.38),
  ],
  leaders: <List<Offset>>[
    <Offset>[
      Offset(125.98, 143.54),
      Offset(125.98, 111.82),
      Offset(224.6, 111.82),
    ],
    <Offset>[
      Offset(138.17, 182.1),
      Offset(151.58, 182.1),
      Offset(151.58, 192.38),
      Offset(224.6, 192.38),
    ],
    <Offset>[
      Offset(147.2, 215.9),
      Offset(158.91, 215.9),
      Offset(158.91, 252.39),
      Offset(224.6, 252.39),
    ],
  ],
  thumbOrigins: <Offset>[Offset(231, 287), Offset(287, 287)],
  switchOrigin: Offset(82, 391),
  tagLeft: 249,
);

const _StageSpec _androidSpec = _StageSpec(
  canvas: Size(372, 520),
  figure: Rect.fromLTWH(17, 61, 220, 359),
  statOrigins: <Offset>[
    Offset(241, 116.55),
    Offset(241, 205.86),
    Offset(241, 265.86),
  ],
  leaders: <List<Offset>>[
    <Offset>[
      Offset(139.07, 171.38),
      Offset(139.07, 136.55),
      Offset(234.6, 136.55),
    ],
    <Offset>[
      Offset(152.49, 213.71),
      Offset(167.25, 213.71),
      Offset(167.25, 225.86),
      Offset(234.6, 225.86),
    ],
    <Offset>[
      Offset(162.41, 250.81),
      Offset(175.29, 250.81),
      Offset(175.29, 285.85),
      Offset(234.6, 285.85),
    ],
  ],
  thumbOrigins: <Offset>[Offset(241, 321), Offset(297, 321)],
  switchOrigin: Offset(91.5, 471),
  tagLeft: 268,
);

/// The leader lines of a rendered view: each starts on its ring (the anchor,
/// in stage coordinates) and ends where the Figma leader ends, at its read-out.
/// A line runs right from the ring, then up or down to the read-out's height,
/// then right to the read-out; the lower the ring the further right it turns,
/// so no two lines meet.
List<List<Offset>> anchoredLeaders(List<Offset> starts, List<Offset> ends) {
  final leaders = List<List<Offset>>.filled(starts.length, const <Offset>[]);
  var turnAfter = double.negativeInfinity;
  for (var i = starts.length - 1; i >= 0; i--) {
    final start = starts[i];
    final end = ends[i];
    final turn = math.min(math.max(start.dx + 12, turnAfter + 10), end.dx - 12);
    turnAfter = turn;
    leaders[i] = <Offset>[
      start,
      Offset(turn, start.dy),
      Offset(turn, end.dy),
      end,
    ];
  }
  return leaders;
}

/// Where [anchor] falls in the figure box of [figure], for a picture of
/// [aspect] width over height shown cover-fitted.
Offset anchorInStage(Offset anchor, double aspect, Rect figure) {
  final scale = math.max(figure.width / aspect, figure.height);
  final width = aspect * scale;
  return Offset(
    figure.left + (figure.width - width) / 2 + anchor.dx * width,
    figure.top + (figure.height - scale) / 2 + anchor.dy * scale,
  );
}

/// YourBodyStage — the Figma `Art · 3D Stage` (29:297, 37:553): the body on
/// a surface card with bust, waist and hips read-outs and leader lines, the
/// "3D Preview" tag, two Angle Thumbs and the Front, Side, Back switch.
///
/// The figure is the rendered view of the chosen angle; when the body has a
/// model ([BodyProfile.modelUrl]) the live viewer draws it instead and the
/// render returns if the viewer fails.
class YourBodyStage extends StatefulWidget {
  const YourBodyStage({
    required this.body,
    this.platform,
    this.surfaceBuilder = modelViewerSurface,
    this.onViewerFailed,
    super.key,
  });

  final BodyProfile body;
  final AppPlatform? platform;

  /// The seam to the platform web view that draws the live model.
  final BodyViewerSurfaceBuilder surfaceBuilder;

  /// Called once when the live viewer fails to show the model.
  final VoidCallback? onViewerFailed;

  @override
  State<YourBodyStage> createState() => _YourBodyStageState();
}

class _YourBodyStageState extends State<YourBodyStage> with ViewerLoadWatch {
  BodyViewAngle _angle = BodyViewAngle.front;
  bool _liveLoaded = false;
  bool _liveFailed = false;
  int _reset = 0;

  @override
  void initState() {
    super.initState();
    if (widget.body.modelUrl != null) watchLoad(_liveFail);
  }

  // The live body could not be drawn: the render stands in where there is
  // one, and the screen says so with Retry.
  void _liveFail() {
    stopWatch();
    if (!mounted || _liveFailed) return;
    setState(() => _liveFailed = true);
    widget.onViewerFailed?.call();
  }

  // Back to the front, framed as first shown (also undoes a drag or a zoom).
  void _resetView() => setState(() {
    _angle = BodyViewAngle.front;
    _reset++;
  });

  void _select(BodyViewAngle angle) {
    if (angle != _angle) setState(() => _angle = angle);
  }

  String _label(BuildContext context, BodyViewAngle angle) {
    final l10n = context.l10n;
    return switch (angle) {
      BodyViewAngle.front => l10n.yourBodyAngleFront,
      BodyViewAngle.side => l10n.yourBodyAngleSide,
      BodyViewAngle.back => l10n.yourBodyAngleBack,
    };
  }

  ImageProvider<Object>? _render(BodyViewAngle angle) {
    final renders = widget.body.renders;
    final url = switch (angle) {
      BodyViewAngle.front => renders.front,
      BodyViewAngle.side => renders.side ?? renders.front,
      BodyViewAngle.back => renders.back ?? renders.front,
    };
    return seedMediaImageOrNull(url, width: ImageWidth.screen);
  }

  String _regionLabel(BuildContext context, BodyRegion region) {
    final l10n = context.l10n;
    return switch (region) {
      BodyRegion.bust => l10n.yourBodyBust,
      BodyRegion.chest => l10n.yourBodyChest,
      BodyRegion.waist => l10n.yourBodyWaist,
      BodyRegion.hips => l10n.yourBodyHips,
    };
  }

  BodyRingAnchors? _anchors(BodyViewAngle angle) {
    final renders = widget.body.renders;
    return switch (angle) {
      BodyViewAngle.front => renders.frontAnchors,
      BodyViewAngle.side =>
        renders.side != null ? renders.sideAnchors : renders.frontAnchors,
      BodyViewAngle.back =>
        renders.back != null ? renders.backAnchors : renders.frontAnchors,
    };
  }

  /// The Figma leaders, or lines that start on the rings of the rendered view
  /// when it says where they are (a live model is drawn by its own camera).
  List<List<Offset>> _leaders(_StageSpec spec) {
    // Nothing to lead to while the live body is still loading.
    if (widget.body.modelUrl != null && !_liveLoaded && !_liveFailed) {
      return const <List<Offset>>[];
    }
    final anchors = _anchors(_angle);
    if (anchors == null || (widget.body.modelUrl != null && !_liveFailed)) {
      return spec.leaders;
    }
    final starts = <Offset>[
      for (final a in <Offset>[anchors.torso, anchors.waist, anchors.hips])
        anchorInStage(a, anchors.aspect, spec.figure),
    ];
    return anchoredLeaders(starts, <Offset>[
      for (final line in spec.leaders) line.last,
    ]);
  }

  Widget _figure(BuildContext context, _StageSpec spec) {
    final l10n = context.l10n;
    final model = widget.body.modelUrl;
    final semantic = l10n.yourBodyAngleSemantic(_label(context, _angle));
    if (model == null || _liveFailed) {
      return AppPhotoSlot(
        image: _render(_angle),
        width: spec.figure.width,
        height: spec.figure.height,
        semanticLabel: semantic,
      );
    }
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    return ClipRRect(
      borderRadius: BorderRadius.circular(radii.lg),
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ColoredBox(color: colors.bgRaised),
          widget.surfaceBuilder(
            context,
            BodyViewerSurfaceSpec(
              modelSource: model,
              environmentImage: kBodyViewerHdriUrl,
              angle: _angle,
              resetCount: _reset,
              onLoaded: () {
                stopWatch();
                if (mounted) setState(() => _liveLoaded = true);
              },
              onFailed: _liveFail,
            ),
          ),
          if (!_liveLoaded) const BodyFigureSkeleton(),
        ],
      ),
    );
  }

  Widget _thumb(BuildContext context, BodyViewAngle angle, Offset origin) {
    final radii = Theme.of(context).extension<AppRadii>()!;
    final label = _label(context, angle);
    return PositionedDirectional(
      start: origin.dx,
      top: origin.dy,
      child: AppPressable(
        onPressed: () => _select(angle),
        semanticLabel: label,
        excludeSemantics: true,
        builder: (context, state) => appDim(
          state,
          Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              AppAngleThumb(label: label, image: _render(angle)),
              PositionedDirectional(
                start: 0,
                top: 0,
                width: 48,
                height: 69,
                child: Stack(
                  clipBehavior: Clip.none,
                  children: appControlOverlays(
                    context,
                    state,
                    radius: BorderRadius.circular(radii.sm),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final platform = AppPlatform.resolve(context, widget.platform);
    final spec = platform.isIos ? _iosSpec : _androidSpec;
    final body = widget.body;
    final l10n = context.l10n;

    final readouts = <({BodyRegion region, double cm})>[
      (region: body.torsoRegion, cm: body.torsoCm),
      (region: BodyRegion.waist, cm: body.waistCm),
      (region: BodyRegion.hips, cm: body.hipCm),
    ];
    final others = <BodyViewAngle>[
      for (final angle in BodyViewAngle.values)
        if (angle != _angle) angle,
    ];

    return Container(
      width: spec.canvas.width,
      height: spec.canvas.height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.bgSurface,
        border: Border.all(color: colors.lineHairline),
        borderRadius: BorderRadius.circular(radii.xl),
      ),
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Positioned.fromRect(rect: spec.figure, child: _figure(context, spec)),
          for (final leader in _leaders(spec))
            Positioned.fill(child: AppLeader(points: leader)),
          for (var i = 0; i < readouts.length; i++)
            PositionedDirectional(
              start: spec.statOrigins[i].dx,
              top: spec.statOrigins[i].dy,
              child: AppStat(
                label: _regionLabel(context, readouts[i].region),
                value: formatCm(readouts[i].cm),
              ),
            ),
          // Over the head the chip would hide the model, so it sits in the
          // top row, left of the preview tag, clear of the figure.
          if (widget.body.modelUrl != null && !_liveFailed && _liveLoaded)
            PositionedDirectional(
              start: spec.figure.left,
              top: AppSpaceTokens.s8,
              child: AppChip(
                label: l10n.yourBodyResetView,
                onPressed: _resetView,
              ),
            ),
          PositionedDirectional(
            start: spec.tagLeft,
            top: AppSpaceTokens.s12 + 1,
            child: AppBadge(
              label: l10n.yourBodyPreviewTag,
              kind: AppBadgeKind.preview3d,
            ),
          ),
          // A thumb is a rendered view: a body drawn only live has none.
          if (!body.renders.isEmpty)
            for (var i = 0; i < others.length; i++)
              _thumb(context, others[i], spec.thumbOrigins[i]),
          PositionedDirectional(
            start: spec.switchOrigin.dx,
            top: spec.switchOrigin.dy,
            child: AppSegmentedControl<BodyViewAngle>(
              segments: <(BodyViewAngle, String)>[
                for (final angle in BodyViewAngle.values)
                  (angle, _label(context, angle)),
              ],
              selected: _angle,
              onChanged: _select,
              platform: platform,
            ),
          ),
        ],
      ),
    );
  }
}
