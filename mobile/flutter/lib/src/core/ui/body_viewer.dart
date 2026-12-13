import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/badge.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/segmented_control.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:material_ui/material_ui.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';

/// The three preset camera angles; [theta] is the orbit azimuth in degrees
/// (0 looks at the front of a glTF body, which faces +Z).
enum BodyViewAngle {
  front(0),
  side(90),
  back(180);

  const BodyViewAngle(this.theta);

  final int theta;

  String label(AppLocalizations l10n) => switch (this) {
    front => l10n.yourBodyAngleFront,
    side => l10n.yourBodyAngleSide,
    back => l10n.yourBodyAngleBack,
  };
}

/// Poly Haven "Studio Small 09" (CC0), 1k; the HDRI the web viewer and the
/// review renders light the body with.
const String kBodyViewerHdriUrl =
    'https://dl.polyhaven.org/file/ph-assets/HDRIs/hdr/1k/studio_small_09_1k.hdr';

/// Soft, even front light that brings the body to the skin tone and
/// brightness of the realistic picture on the Photo tab (measured against
/// it: grey top 154 against 165, thigh skin 126,71,46 against 141,96,70).
const double kBodyViewerExposure = 2.6;
const double kBodyViewerShadow = 0.4;

/// What the platform surface needs to draw one body view.
class BodyViewerSurfaceSpec {
  const BodyViewerSurfaceSpec({
    required this.modelSource,
    required this.environmentImage,
    required this.angle,
    required this.onLoaded,
    required this.onFailed,
    this.resetCount = 0,
    this.reduceMotion = false,
  });

  final String modelSource;
  final String environmentImage;
  final BodyViewAngle angle;
  final VoidCallback onLoaded;
  final VoidCallback onFailed;

  /// Bumped by Reset View: the surface returns to the angle's own camera.
  final int resetCount;

  /// The camera jumps to its view instead of turning to it.
  final bool reduceMotion;
}

/// The seam between [BodyViewer3D] and the platform web view.
typedef BodyViewerSurfaceBuilder =
    Widget Function(BuildContext context, BodyViewerSurfaceSpec spec);

const String _channel = 'BodyViewer';

// ACES filmic tone mapping and load/error reports from model-viewer. An
// HDRI that cannot be fetched (offline) rejects inside model-viewer with a
// network error or one naming the image and leaves the body unlit; the
// built-in neutral environment replaces it. Other rejections are left alone.
const String _viewerJs =
    '''
const viewer = document.querySelector('model-viewer');
viewer.setAttribute('tone-mapping', 'aces');
viewer.addEventListener('load', () => $_channel.postMessage('load'));
viewer.addEventListener('error', () => $_channel.postMessage('error'));
window.addEventListener('unhandledrejection', (event) => {
  const env = viewer.environmentImage;
  if (!env || env === 'neutral') return;
  const reason = event.reason;
  const text = String((reason && (reason.message || reason.url)) || reason);
  if (text.includes(env) || /failed to fetch|load failed|networkerror/i.test(text)) {
    viewer.environmentImage = 'neutral';
  }
});
''';

String _orbitFor(BodyViewAngle angle) => '${angle.theta}deg 84deg auto';

/// The script that turns the live viewer to [angle], framed as first shown
/// (orbit radius and field of view back to their defaults, which also undoes
/// a pinch zoom). It runs inside a function: a web view evaluates every
/// script in one global scope, so a top-level `const` would throw on its
/// second run and every tap after the first would do nothing. [instant]
/// jumps the camera, for reduced motion.
@visibleForTesting
String bodyViewerAimScript(BodyViewAngle angle, {bool instant = false}) =>
    '(function () {'
    " var v = document.querySelector('model-viewer'); if (!v) return;"
    " v.cameraOrbit = '${_orbitFor(angle)}'; v.fieldOfView = '28deg';"
    " v.cameraTarget = 'auto auto auto';"
    '${instant ? ' v.jumpCameraToGoal();' : ''}'
    ' })();';

/// Production surface: model-viewer (three.js PBR, clearcoat, sheen, IBL
/// from the HDRI, soft contact shadow) in a web view. The web view is built
/// once per model; a new angle re-aims the camera in place.
Widget modelViewerSurface(BuildContext context, BodyViewerSurfaceSpec spec) {
  return _ModelViewerSurface(
    key: ValueKey<String>(spec.modelSource),
    spec: spec,
  );
}

class _ModelViewerSurface extends StatefulWidget {
  const _ModelViewerSurface({required this.spec, super.key});

  final BodyViewerSurfaceSpec spec;

  @override
  State<_ModelViewerSurface> createState() => _ModelViewerSurfaceState();
}

class _ModelViewerSurfaceState extends State<_ModelViewerSurface> {
  Future<void> Function(String)? _runJs;
  bool _loaded = false;

  void _aim() {
    final run = _runJs;
    if (run == null || !_loaded) return;
    unawaited(
      run(
        bodyViewerAimScript(
          widget.spec.angle,
          instant: widget.spec.reduceMotion,
        ),
      ).catchError((Object _) {}),
    );
  }

  @override
  void didUpdateWidget(_ModelViewerSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.angle != widget.spec.angle ||
        oldWidget.spec.resetCount != widget.spec.resetCount) {
      _aim();
    }
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.spec;
    return ModelViewer(
      src: spec.modelSource,
      alt: context.l10n.measureBodyModelAlt,
      environmentImage: spec.environmentImage,
      disablePan: true,
      cameraOrbit: _orbitFor(spec.angle),
      cameraTarget: 'auto auto auto',
      fieldOfView: '28deg',
      minCameraOrbit: 'auto 40deg auto',
      maxCameraOrbit: 'auto 100deg auto',
      exposure: kBodyViewerExposure,
      shadowIntensity: kBodyViewerShadow,
      shadowSoftness: 1,
      interactionPrompt: InteractionPrompt.none,
      debugLogging: false,
      relatedJs: _viewerJs,
      onWebViewCreated: (controller) => _runJs = controller.runJavaScript,
      javascriptChannels: <JavascriptChannel>{
        JavascriptChannel(
          _channel,
          onMessageReceived: (message) {
            if (message.message == 'load') {
              _loaded = true;
              // A tap that landed before the model loaded is applied now.
              _aim();
              widget.spec.onLoaded();
            }
            if (message.message == 'error') widget.spec.onFailed();
          },
        ),
      },
    );
  }
}

/// BodyFigureSkeleton — the body-shaped [Skeleton] block of Figma Your Body ·
/// Loading (1045:214310, 200 by 327 in the 353 by 440 stage) that stands in
/// the stage while the 3D model downloads: centred, 74% of the stage tall,
/// in the same ratio. Nothing here is announced.
class BodyFigureSkeleton extends StatelessWidget {
  const BodyFigureSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final radii = Theme.of(context).extension<AppRadii>()!;
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) {
          final height = box.maxHeight.isFinite ? box.maxHeight * 0.74 : 327.0;
          return Center(
            child: Skeleton.block(
              width: height * 200 / 327,
              height: height,
              radius: radii.lg,
            ),
          );
        },
      ),
    );
  }
}

/// BodyViewer3D — the Figma `Art · 3D Stage` (29:297): the photoreal 3D body
/// (.glb from the body3d exporter) on a rounded surface stage with the
/// "3D Preview" tag and a Front / Side / Back segmented control; web sibling
/// `BodyViewer.tsx`. [ringsModelSource] is the same body exported with the
/// measurement rings; when given, a toggle swaps to it.
class BodyViewer3D extends StatefulWidget {
  const BodyViewer3D({
    required this.modelSource,
    this.ringsModelSource,
    this.environmentImage = kBodyViewerHdriUrl,
    this.initialAngle = BodyViewAngle.front,
    this.surfaceBuilder = modelViewerSurface,
    this.height = 440,
    this.previewLabel,
    this.flat = false,
    super.key,
  });

  /// Edge to edge: no border, no radius, on the page ground.
  final bool flat;

  /// An `assets/...` key, `file://` URI or `https://` URL of a .glb.
  final String modelSource;

  final String? ringsModelSource;

  /// Equirectangular .hdr (or the built-in `neutral` / `legacy`).
  final String environmentImage;

  final BodyViewAngle initialAngle;

  final BodyViewerSurfaceBuilder surfaceBuilder;

  final double height;

  /// The corner tag, exactly as Figma draws it.
  final String? previewLabel;

  @override
  State<BodyViewer3D> createState() => _BodyViewer3DState();
}

class _BodyViewer3DState extends State<BodyViewer3D> {
  late BodyViewAngle _angle = widget.initialAngle;
  bool _rings = false;
  bool _loaded = false;
  bool _failed = false;
  int _attempt = 0;
  int _reset = 0;

  // Back to the front, framed as first shown (also undoes a drag or a zoom).
  void _resetView() => setState(() {
    _angle = BodyViewAngle.front;
    _reset++;
  });

  // The camera moves inside the live web view; only a model swap reloads.
  void _setAngle(BodyViewAngle angle) {
    if (angle == _angle) return;
    setState(() => _angle = angle);
  }

  void _retry() {
    setState(() {
      _failed = false;
      _loaded = false;
      _attempt++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;

    if (_failed) {
      return AppBanner(
        message: context.l10n.yourBodyViewerFailed,
        tone: BannerTone.warn,
        actionLabel: context.l10n.yourBodyViewerRetry,
        onAction: _retry,
      );
    }

    final rings = widget.ringsModelSource;
    final source = _rings && rings != null ? rings : widget.modelSource;
    return Container(
      height: widget.height,
      clipBehavior: Clip.antiAlias,
      decoration: widget.flat
          ? const BoxDecoration()
          : BoxDecoration(
              color: colors.bgSurface,
              border: Border.all(color: colors.lineHairline),
              borderRadius: BorderRadius.circular(radii.xl),
            ),
      child: Column(
        children: <Widget>[
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                KeyedSubtree(
                  key: ValueKey<int>(_attempt),
                  child: widget.surfaceBuilder(
                    context,
                    BodyViewerSurfaceSpec(
                      modelSource: source,
                      environmentImage: widget.environmentImage,
                      angle: _angle,
                      resetCount: _reset,
                      reduceMotion: MediaQuery.disableAnimationsOf(context),
                      onLoaded: () {
                        if (mounted) setState(() => _loaded = true);
                      },
                      onFailed: () {
                        if (mounted) setState(() => _failed = true);
                      },
                    ),
                  ),
                ),
                if (!_loaded) const BodyFigureSkeleton(),
                PositionedDirectional(
                  top: AppSpaceTokens.s12,
                  end: AppSpaceTokens.s14,
                  child: AppBadge(
                    label:
                        widget.previewLabel ?? context.l10n.yourBodyPreviewTag,
                    kind: AppBadgeKind.preview3d,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpaceTokens.s12,
              AppSpaceTokens.s8,
              AppSpaceTokens.s12,
              AppSpaceTokens.s12,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: AppSpaceTokens.s8,
                children: <Widget>[
                  AppSegmentedControl<BodyViewAngle>(
                    segments: <(BodyViewAngle, String)>[
                      for (final angle in BodyViewAngle.values)
                        (angle, angle.label(context.l10n)),
                    ],
                    selected: _angle,
                    onChanged: _setAngle,
                  ),
                  AppSegmentedAction(
                    label: context.l10n.yourBodyResetView,
                    onPressed: _resetView,
                  ),
                  if (rings != null)
                    AppChip(
                      label: context.l10n.copy005,
                      selected: _rings,
                      onPressed: () => setState(() {
                        _rings = !_rings;
                        _loaded = false;
                      }),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
