import 'dart:async';

import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/banner.dart';
import 'package:material_ui/material_ui.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';

/// The three preset camera angles; [theta] is the orbit azimuth in degrees
/// (0 looks at the front of a glTF body, which faces +Z).
enum BodyViewAngle {
  front('Front', 0),
  side('Side', 90),
  back('Back', 180);

  const BodyViewAngle(this.label, this.theta);

  final String label;
  final int theta;
}

/// Poly Haven "Studio Small 09" (CC0), 1k; the HDRI the web viewer and the
/// review renders light the body with.
const String kBodyViewerHdriUrl =
    'https://dl.polyhaven.org/file/ph-assets/HDRIs/hdr/1k/studio_small_09_1k.hdr';

/// What the platform surface needs to draw one body view.
class BodyViewerSurfaceSpec {
  const BodyViewerSurfaceSpec({
    required this.modelSource,
    required this.environmentImage,
    required this.angle,
    required this.onLoaded,
    required this.onFailed,
  });

  final String modelSource;
  final String environmentImage;
  final BodyViewAngle angle;
  final VoidCallback onLoaded;
  final VoidCallback onFailed;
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
    final orbit = _orbitFor(widget.spec.angle);
    unawaited(
      run(
        "const v = document.querySelector('model-viewer'); "
        "if (v) v.cameraOrbit = '$orbit';",
      ),
    );
  }

  @override
  void didUpdateWidget(_ModelViewerSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.angle != widget.spec.angle) _aim();
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.spec;
    return ModelViewer(
      src: spec.modelSource,
      alt: 'A 3D model of the body',
      environmentImage: spec.environmentImage,
      disablePan: true,
      cameraOrbit: _orbitFor(spec.angle),
      cameraTarget: 'auto auto auto',
      fieldOfView: '28deg',
      minCameraOrbit: 'auto 40deg auto',
      maxCameraOrbit: 'auto 100deg auto',
      exposure: 1,
      shadowIntensity: 1,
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

/// BodyViewer3D — the photoreal 3D body (.glb from the body3d exporter)
/// with Front / Side / Back presets and orbit; web sibling
/// `BodyViewer.tsx`. [ringsModelSource] is the same body exported with the
/// measurement rings; when given, a toggle swaps to it.
class BodyViewer3D extends StatefulWidget {
  const BodyViewer3D({
    required this.modelSource,
    this.ringsModelSource,
    this.environmentImage = kBodyViewerHdriUrl,
    this.initialAngle = BodyViewAngle.front,
    this.surfaceBuilder = modelViewerSurface,
    this.height = 420,
    super.key,
  });

  /// An `assets/...` key, `file://` URI or `https://` URL of a .glb.
  final String modelSource;

  final String? ringsModelSource;

  /// Equirectangular .hdr (or the built-in `neutral` / `legacy`).
  final String environmentImage;

  final BodyViewAngle initialAngle;

  final BodyViewerSurfaceBuilder surfaceBuilder;

  final double height;

  @override
  State<BodyViewer3D> createState() => _BodyViewer3DState();
}

class _BodyViewer3DState extends State<BodyViewer3D> {
  late BodyViewAngle _angle = widget.initialAngle;
  bool _rings = false;
  bool _loaded = false;
  bool _failed = false;
  int _attempt = 0;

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
        message: 'The 3D body could not be shown on this device.',
        tone: BannerTone.warn,
        actionLabel: 'Retry',
        onAction: _retry,
      );
    }

    final rings = widget.ringsModelSource;
    final source = _rings && rings != null ? rings : widget.modelSource;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        ClipRRect(
          borderRadius: radii.cardRadius,
          child: Container(
            height: widget.height,
            decoration: BoxDecoration(
              color: colors.bgElev,
              border: Border.all(color: colors.border),
              borderRadius: radii.cardRadius,
            ),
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
                      onLoaded: () {
                        if (mounted) setState(() => _loaded = true);
                      },
                      onFailed: () {
                        if (mounted) setState(() => _failed = true);
                      },
                    ),
                  ),
                ),
                if (!_loaded)
                  const Center(
                    child: SizedBox.square(
                      dimension: 24,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: <Widget>[
            for (final angle in BodyViewAngle.values)
              _ViewPill(
                label: angle.label,
                selected: angle == _angle,
                onTap: () => _setAngle(angle),
              ),
            if (rings != null)
              _ViewPill(
                label: 'Measurement Rings',
                selected: _rings,
                onTap: () => setState(() {
                  _rings = !_rings;
                  _loaded = false;
                }),
              ),
          ],
        ),
      ],
    );
  }
}

/// A view chip: 44 px target, pointer cursor, hover, pressed and keyboard
/// focus states on one short easing (instant under reduced motion); web
/// sibling is `Chip` in `BodyViewerCanvas.tsx`.
class _ViewPill extends StatefulWidget {
  const _ViewPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_ViewPill> createState() => _ViewPillState();
}

class _ViewPillState extends State<_ViewPill> {
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  void _setPressed(bool value) {
    if (_pressed != value) setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final motion = theme.extension<AppMotion>()!;
    final typography = theme.extension<AppTypography>()!;
    final selected = widget.selected;

    // Web sibling recipe: selected darkens the solid fill on hover and
    // press; default tints the fill and strengthens the border.
    final Color fill;
    final Color border;
    if (selected) {
      fill = _pressed
          ? colors.text.withValues(alpha: 0.7)
          : _hovered
          ? colors.text.withValues(alpha: 0.85)
          : colors.text;
      border = Colors.transparent;
    } else {
      fill = _pressed
          ? Color.alphaBlend(
              const Color(0xFF808080).withValues(alpha: 0.18),
              colors.bgElev,
            )
          : _hovered
          ? Color.alphaBlend(
              colors.border.withValues(alpha: 0.3),
              colors.bgElev,
            )
          : colors.bgElev;
      border = _hovered || _pressed
          ? colors.text2.withValues(alpha: 0.4)
          : colors.border;
    }
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : motion.fast;

    return Semantics(
      button: true,
      selected: selected,
      label: widget.label,
      excludeSemantics: true,
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (value) => setState(() => _hovered = value),
        onShowFocusHighlight: (value) => setState(() => _focused = value),
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _setPressed(true),
          onTapUp: (_) => _setPressed(false),
          onTapCancel: () => _setPressed(false),
          onTap: widget.onTap,
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              AnimatedContainer(
                duration: duration,
                curve: motion.standardEasing,
                constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                decoration: BoxDecoration(
                  color: fill,
                  border: Border.all(color: border),
                  borderRadius: radii.pillRadius,
                ),
                child: Center(
                  widthFactor: 1,
                  heightFactor: 1,
                  child: Text(
                    widget.label,
                    style: typography.caption13.copyWith(
                      fontWeight: FontWeight.w600,
                      color: selected ? colors.bg : colors.text,
                    ),
                  ),
                ),
              ),
              if (_focused)
                Positioned(
                  left: -4,
                  top: -4,
                  right: -4,
                  bottom: -4,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        border: Border.all(color: colors.accentStart, width: 2),
                        borderRadius: radii.pillRadius,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
