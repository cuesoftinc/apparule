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

// ACES filmic tone mapping and load/error reports from model-viewer.
const String _viewerJs =
    '''
const viewer = document.querySelector('model-viewer');
viewer.setAttribute('tone-mapping', 'aces');
viewer.addEventListener('load', () => $_channel.postMessage('load'));
viewer.addEventListener('error', () => $_channel.postMessage('error'));
''';

/// Production surface: model-viewer (three.js PBR, clearcoat, sheen, IBL
/// from the HDRI, soft contact shadow) in a web view.
Widget modelViewerSurface(BuildContext context, BodyViewerSurfaceSpec spec) {
  return ModelViewer(
    // New key per angle: model_viewer_plus reads its attributes once.
    key: ValueKey<String>('${spec.modelSource}|${spec.angle.name}'),
    src: spec.modelSource,
    alt: 'A 3D model of the body, ${spec.angle.label.toLowerCase()} view',
    environmentImage: spec.environmentImage,
    disablePan: true,
    cameraOrbit: '${spec.angle.theta}deg 84deg auto',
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
    javascriptChannels: <JavascriptChannel>{
      JavascriptChannel(
        _channel,
        onMessageReceived: (message) {
          if (message.message == 'load') spec.onLoaded();
          if (message.message == 'error') spec.onFailed();
        },
      ),
    },
  );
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

  void _setAngle(BodyViewAngle angle) {
    if (angle == _angle) return;
    setState(() {
      _angle = angle;
      _loaded = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;

    if (_failed) {
      return const AppBanner(
        message: 'The 3D body could not be shown on this device.',
        tone: BannerTone.warn,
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
                widget.surfaceBuilder(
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
                label: 'Measurement rings',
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

class _ViewPill extends StatelessWidget {
  const _ViewPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    return Semantics(
      button: true,
      selected: selected,
      label: label,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? colors.text : colors.bgElev,
              border: Border.all(
                color: selected ? Colors.transparent : colors.border,
              ),
              borderRadius: radii.pillRadius,
            ),
            child: Text(
              label,
              style: typography.caption13.copyWith(
                fontWeight: FontWeight.w600,
                color: selected ? colors.bg : colors.text,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
