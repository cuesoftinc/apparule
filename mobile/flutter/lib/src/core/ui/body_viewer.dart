import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:apparule/src/core/ui/local_glb.dart';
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

/// How long a 3D view may take to draw its body before it reads as failed: a
/// page that never answers must not leave a skeleton standing for ever. It
/// outlasts [LocalGlb]'s own download clocks (connect, answer and body), so
/// a slow download fails with its own reason first.
const Duration kViewerLoadTimeout = Duration(seconds: 150);

/// The one failed state of every 3D view (the Measure tab, Your Body, the
/// Vault band and Try On): why it could not be shown, and Retry, where the
/// body would stand. Nothing is ever drawn over it.
class ViewerFailed extends StatelessWidget {
  const ViewerFailed({required this.onRetry, this.message, super.key});

  final VoidCallback onRetry;

  /// Defaults to "The 3D body could not be shown on this device."
  final String? message;

  @override
  Widget build(BuildContext context) => AppBanner(
    message: message ?? context.l10n.yourBodyViewerFailed,
    tone: BannerTone.warn,
    actionLabel: context.l10n.yourBodyViewerRetry,
    onAction: onRetry,
  );
}

/// The load clock every 3D view runs: [watchLoad] when its surface starts,
/// [stopWatch] when the surface says loaded or failed. A surface that says
/// neither within [kViewerLoadTimeout] is reported (with its reason) and
/// treated as failed.
mixin ViewerLoadWatch<T extends StatefulWidget> on State<T> {
  Timer? _loadWatch;

  void watchLoad(VoidCallback onTimeout) {
    _loadWatch?.cancel();
    _loadWatch = Timer(kViewerLoadTimeout, () {
      _loadWatch = null;
      if (!mounted) return;
      reportGlbFailure('timeout ${kViewerLoadTimeout.inSeconds}s');
      onTimeout();
    });
  }

  void stopWatch() {
    _loadWatch?.cancel();
    _loadWatch = null;
  }

  @override
  void dispose() {
    _loadWatch?.cancel();
    super.dispose();
  }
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
const double kBodyViewerShadowSoftness = 1;

/// The one lighting of every 3D body on the phone: the Measure body and the
/// Try On body are drawn by [buildBodyModelViewer], so the same person looks
/// the same in both. A test fails the build if a second model-viewer or its
/// own exposure or shadow appears anywhere else.
const String kBodyViewerToneMapping = 'aces';

/// What the platform surface needs to draw one body view.
class BodyViewerSurfaceSpec {
  const BodyViewerSurfaceSpec({
    required this.modelSource,
    required this.environmentImage,
    required this.angle,
    required this.onLoaded,
    required this.onFailed,
    this.onMoved,
    this.resetCount = 0,
    this.reduceMotion = false,
  });

  final String modelSource;
  final String environmentImage;
  final BodyViewAngle angle;
  final VoidCallback onLoaded;
  final VoidCallback onFailed;

  /// The person turned or zoomed the body by hand.
  final VoidCallback? onMoved;

  /// Bumped by Reset View: the surface returns to the angle's own camera.
  final int resetCount;

  /// The camera jumps to its view instead of turning to it.
  final bool reduceMotion;
}

/// The seam between [BodyViewer3D] and the platform web view.
typedef BodyViewerSurfaceBuilder =
    Widget Function(
      BuildContext context,
      BodyViewerSurfaceSpec spec,
    );

const String _channel = 'BodyViewer';

/// The script every 3D body view runs: ACES filmic tone mapping, load and
/// error reports to [channel], and [extra] (a surface's own listeners). An
/// HDRI that cannot be fetched (offline) rejects inside model-viewer with a
/// network error or one naming the image and leaves the body unlit; the
/// built-in neutral environment replaces it. Other rejections are left alone.
@visibleForTesting
String bodyViewerScript(String channel, {String extra = ''}) =>
    '''
const viewer = document.querySelector('model-viewer');
viewer.setAttribute('tone-mapping', '$kBodyViewerToneMapping');
viewer.addEventListener('load', () => $channel.postMessage('load'));
${glbErrorReportJs(channel)}
$extra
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

/// The one model-viewer of every 3D body: the lighting (HDRI, exposure,
/// shadow, softness, tone mapping) is fixed here; a surface chooses only its
/// model, label, camera, channel and listeners.
Widget buildBodyModelViewer({
  required String src,
  required String alt,
  required String channel,
  required String cameraOrbit,
  required void Function(Future<void> Function(String)) onRunJs,
  required Set<JavascriptChannel> javascriptChannels,
  String environmentImage = kBodyViewerHdriUrl,
  String extraJs = '',
}) => ModelViewer(
  src: src,
  alt: alt,
  environmentImage: environmentImage,
  disablePan: true,
  cameraOrbit: cameraOrbit,
  cameraTarget: 'auto auto auto',
  fieldOfView: '28deg',
  minCameraOrbit: 'auto 40deg auto',
  maxCameraOrbit: 'auto 100deg auto',
  exposure: kBodyViewerExposure,
  shadowIntensity: kBodyViewerShadow,
  shadowSoftness: kBodyViewerShadowSoftness,
  interactionPrompt: InteractionPrompt.none,
  debugLogging: false,
  relatedJs: bodyViewerScript(channel, extra: extraJs),
  onWebViewCreated: (controller) => onRunJs(controller.runJavaScript),
  javascriptChannels: javascriptChannels,
);

// Hand-turn and zoom reports: the Measure body's camera is driven from outside.
const String _movedJs =
    '''
viewer.addEventListener('camera-change', (event) => {
  if (event.detail && event.detail.source === 'user-interaction') {
    $_channel.postMessage('moved');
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
    return LocalGlb(
      source: spec.modelSource,
      onFailed: spec.onFailed,
      builder: (context, source) => buildBodyModelViewer(
        src: source,
        alt: context.l10n.measureBodyModelAlt,
        channel: _channel,
        environmentImage: spec.environmentImage,
        cameraOrbit: _orbitFor(spec.angle),
        extraJs: _movedJs,
        onRunJs: (run) => _runJs = run,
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
              if (message.message.startsWith('error')) {
                reportGlbFailure('model-viewer ${message.message}');
                widget.spec.onFailed();
              }
              if (message.message == 'moved') widget.spec.onMoved?.call();
            },
          ),
        },
      ),
    );
  }
}

/// BodyFigureSkeleton — the body-shaped [Skeleton] block of Figma Your Body ·
/// Loading (1045:214310, 200 by 327 in the 353 by 440 stage) that stands in
/// the stage while the 3D model downloads: centred, 74% of the stage tall,
/// in the same ratio. [standing] is the Measure tab's: the whole stage tall,
/// a 250 by 424 capsule (Figma Measure redesign, Body Skeleton). Nothing here
/// is announced.
class BodyFigureSkeleton extends StatelessWidget {
  const BodyFigureSkeleton({this.standing = false, super.key});

  final bool standing;

  @override
  Widget build(BuildContext context) {
    final radii = Theme.of(context).extension<AppRadii>()!;
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, box) {
          final height = box.maxHeight.isFinite
              ? box.maxHeight * (standing ? 1 : 0.74)
              : 327.0;
          return Center(
            child: Skeleton.block(
              width: height * (standing ? 250 / 424 : 200 / 327),
              height: height,
              radius: standing ? radii.full : radii.lg,
            ),
          );
        },
      ),
    );
  }
}

/// BodyViewer3D — the photoreal 3D body (.glb from the body3d exporter) on the
/// page ground, no card; web sibling `BodyViewer.tsx`. The camera is driven
/// from outside: [angle] aims it at Front, Side or Back, a new [resetCount]
/// frames it as first shown (also undoing a drag or a zoom), and [onMoved]
/// reports a hand-turned or zoomed body.
class BodyViewer3D extends StatefulWidget {
  const BodyViewer3D({
    required this.modelSource,
    this.environmentImage = kBodyViewerHdriUrl,
    this.angle = BodyViewAngle.front,
    this.resetCount = 0,
    this.onMoved,
    this.surfaceBuilder = modelViewerSurface,
    this.height = 440,
    this.overlay,
    super.key,
  });

  /// An `assets/...` key, `file://` URI or `https://` URL of a .glb.
  final String modelSource;

  /// Equirectangular .hdr (or the built-in `neutral` / `legacy`).
  final String environmentImage;

  final BodyViewAngle angle;
  final int resetCount;
  final VoidCallback? onMoved;

  final BodyViewerSurfaceBuilder surfaceBuilder;

  final double height;

  /// Drawn over the body once it has loaded (the Measure rings), never over
  /// its skeleton or its error.
  final Widget? overlay;

  @override
  State<BodyViewer3D> createState() => _BodyViewer3DState();
}

class _BodyViewer3DState extends State<BodyViewer3D> with ViewerLoadWatch {
  bool _loaded = false;
  bool _failed = false;
  int _attempt = 0;

  @override
  void initState() {
    super.initState();
    watchLoad(_fail);
  }

  void _fail() {
    stopWatch();
    if (mounted) setState(() => _failed = true);
  }

  void _retry() {
    setState(() {
      _failed = false;
      _loaded = false;
      _attempt++;
    });
    watchLoad(_fail);
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return ViewerFailed(onRetry: _retry);

    return SizedBox(
      height: widget.height,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          KeyedSubtree(
            key: ValueKey<int>(_attempt),
            child: widget.surfaceBuilder(
              context,
              BodyViewerSurfaceSpec(
                modelSource: widget.modelSource,
                environmentImage: widget.environmentImage,
                angle: widget.angle,
                resetCount: widget.resetCount,
                reduceMotion: MediaQuery.disableAnimationsOf(context),
                onMoved: widget.onMoved,
                onLoaded: () {
                  stopWatch();
                  if (mounted) setState(() => _loaded = true);
                },
                onFailed: _fail,
              ),
            ),
          ),
          if (!_loaded) const BodyFigureSkeleton(standing: true),
          if (_loaded && widget.overlay != null) widget.overlay!,
        ],
      ),
    );
  }
}
