import 'dart:async';
import 'dart:convert';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/body_viewer.dart';
import 'package:apparule/src/core/ui/local_glb.dart';
import 'package:apparule/src/features/tryon/domain/garment_3d.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:model_viewer_plus/model_viewer_plus.dart';

/// How the garment looks on the stage: the fabric's material and the colour,
/// both applied to the garment's materials in the live viewer.
@immutable
class TryOnAppearance {
  const TryOnAppearance({this.fabric, this.colourHex});

  /// Null keeps the garment's own material.
  final FabricPreset? fabric;

  /// `#rrggbb`; null keeps the garment's own colour.
  final String? colourHex;

  @override
  bool operator ==(Object other) =>
      other is TryOnAppearance &&
      other.fabric?.id == fabric?.id &&
      other.colourHex == colourHex;

  @override
  int get hashCode => Object.hash(fabric?.id, colourHex);

  /// The script that sets this appearance on the viewer's materials. The
  /// garment is the materials whose name holds `garment`, `dress` or `cloth`;
  /// a glb that names none has every material but skin, hair and eyes
  /// treated as the garment. The first call keeps each material's own values
  /// so a null fabric or colour restores them.
  String get script {
    final params = jsonEncode(<String, Object?>{
      'colour': colourHex,
      'roughness': fabric?.roughness,
      'metalness': fabric?.metalness,
    });
    return '''
(function (a) {
  const v = document.querySelector('model-viewer');
  if (!v || !v.model) return;
  const all = v.model.materials;
  const named = all.filter((m) => /garment|dress|cloth/i.test(m.name || ''));
  const picked = named.length
    ? named
    : all.filter((m) => !/skin|body|hair|eye|teeth|lash|brow|nail/i.test(m.name || ''));
  window.__apparuleOriginal = window.__apparuleOriginal || {};
  picked.forEach((m) => {
    const key = all.indexOf(m);
    const pbr = m.pbrMetallicRoughness;
    if (!window.__apparuleOriginal[key]) {
      window.__apparuleOriginal[key] = {
        colour: pbr.baseColorFactor.slice(),
        roughness: pbr.roughnessFactor,
        metalness: pbr.metallicFactor,
      };
    }
    const own = window.__apparuleOriginal[key];
    if (a.colour) {
      const n = parseInt(a.colour.slice(1), 16);
      pbr.setBaseColorFactor([((n >> 16) & 255) / 255, ((n >> 8) & 255) / 255, (n & 255) / 255, own.colour[3]]);
    } else {
      pbr.setBaseColorFactor(own.colour);
    }
    pbr.setRoughnessFactor(a.roughness == null ? own.roughness : a.roughness);
    pbr.setMetallicFactor(a.metalness == null ? own.metalness : a.metalness);
  });
})($params);
''';
  }
}

/// What the platform surface needs to draw the stage.
class TryOnStageSurfaceSpec {
  const TryOnStageSurfaceSpec({
    required this.glbUrl,
    required this.appearance,
    required this.onLoaded,
    required this.onFailed,
  });

  final String glbUrl;
  final TryOnAppearance appearance;
  final VoidCallback onLoaded;
  final VoidCallback onFailed;
}

/// The seam between [TryOnBodyStage] and the web view; tests pass their own.
typedef TryOnStageSurfaceBuilder =
    Widget Function(BuildContext context, TryOnStageSurfaceSpec spec);

/// The surface every [TryOnBodyStage] draws when it is given none: the web
/// view. Tests and goldens override it with a stand-in.
final Provider<TryOnStageSurfaceBuilder> tryOnStageSurfaceProvider =
    Provider<TryOnStageSurfaceBuilder>((ref) => modelViewerStageSurface);

/// TryOnBodyStage — the one place Try On and the sketch preview mount the 3D
/// viewer: the glb at [glbUrl] (the shopper's body wearing the garment, or a
/// garment alone) turned and zoomed with the finger, its garment retinted and
/// re-materialled in place through [appearance] without reloading the model.
///
/// Built on the same model-viewer surface as `BodyViewer3D`
/// (`core/ui/body_viewer.dart`). The reusable 3D body widget of the body
/// branch replaces the body of [_ModelViewerStageSurface] (or the
/// [surfaceBuilder] default) and nothing else: every caller passes only
/// [glbUrl], [appearance] and the load callbacks.
class TryOnBodyStage extends ConsumerStatefulWidget {
  const TryOnBodyStage({
    required this.glbUrl,
    this.appearance = const TryOnAppearance(),
    this.onLoaded,
    this.onFailed,
    this.semanticLabel,
    this.surfaceBuilder,
    super.key,
  });

  /// An `https://` URL or `file://` URI of a glb.
  final String glbUrl;

  /// Applied as the model loads and again whenever it changes.
  final TryOnAppearance appearance;

  final VoidCallback? onLoaded;
  final VoidCallback? onFailed;
  final String? semanticLabel;

  /// Null draws [tryOnStageSurfaceProvider]'s surface.
  final TryOnStageSurfaceBuilder? surfaceBuilder;

  @override
  ConsumerState<TryOnBodyStage> createState() => _TryOnBodyStageState();
}

class _TryOnBodyStageState extends ConsumerState<TryOnBodyStage>
    with ViewerLoadWatch {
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
    if (!mounted || _failed) return;
    setState(() => _failed = true);
    widget.onFailed?.call();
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
    final l10n = context.l10n;
    if (_failed) {
      return ViewerFailed(message: l10n.tryOnStageFailed, onRetry: _retry);
    }
    final fallback = ref.watch(tryOnStageSurfaceProvider);
    final surface = widget.surfaceBuilder ?? fallback;
    return Semantics(
      label: widget.semanticLabel,
      image: true,
      child: TryOnStageCard(
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            KeyedSubtree(
              key: ValueKey<int>(_attempt),
              child: surface(
                context,
                TryOnStageSurfaceSpec(
                  glbUrl: widget.glbUrl,
                  appearance: widget.appearance,
                  onLoaded: () {
                    stopWatch();
                    if (!mounted) return;
                    setState(() => _loaded = true);
                    widget.onLoaded?.call();
                  },
                  onFailed: _fail,
                ),
              ),
            ),
            if (!_loaded) const BodyFigureSkeleton(),
          ],
        ),
      ),
    );
  }
}

/// The rounded surface card the stage, its skeleton and the fitting state
/// are drawn on, so all three are the same shape.
class TryOnStageCard extends StatelessWidget {
  const TryOnStageCard({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: colors.bgSurface,
        border: Border.all(color: colors.lineHairline),
        borderRadius: BorderRadius.circular(radii.xl),
      ),
      child: child,
    );
  }
}

const String _channel = 'TryOnStage';

final String _viewerJs =
    '''
const viewer = document.querySelector('model-viewer');
viewer.setAttribute('tone-mapping', 'aces');
viewer.addEventListener('load', () => $_channel.postMessage('load'));
${glbErrorReportJs(_channel)}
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

/// Production surface: model-viewer in a web view, built once per glb. The
/// appearance is applied as the model loads and on every later change.
Widget modelViewerStageSurface(
  BuildContext context,
  TryOnStageSurfaceSpec spec,
) => _ModelViewerStageSurface(key: ValueKey<String>(spec.glbUrl), spec: spec);

class _ModelViewerStageSurface extends StatefulWidget {
  const _ModelViewerStageSurface({required this.spec, super.key});

  final TryOnStageSurfaceSpec spec;

  @override
  State<_ModelViewerStageSurface> createState() =>
      _ModelViewerStageSurfaceState();
}

class _ModelViewerStageSurfaceState extends State<_ModelViewerStageSurface> {
  Future<void> Function(String)? _runJs;
  bool _loaded = false;

  void _apply() {
    final run = _runJs;
    if (run == null || !_loaded) return;
    unawaited(run(widget.spec.appearance.script));
  }

  @override
  void didUpdateWidget(_ModelViewerStageSurface oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.spec.appearance != widget.spec.appearance) _apply();
  }

  @override
  Widget build(BuildContext context) {
    final spec = widget.spec;
    return LocalGlb(
      source: spec.glbUrl,
      onFailed: spec.onFailed,
      builder: (context, source) => ModelViewer(
        src: source,
        alt: context.l10n.tryOnStageAlt,
        environmentImage: kBodyViewerHdriUrl,
        disablePan: true,
        cameraOrbit: '0deg 84deg auto',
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
                _apply();
                widget.spec.onLoaded();
              }
              if (message.message.startsWith('error')) {
                reportGlbFailure('model-viewer ${message.message}');
                widget.spec.onFailed();
              }
            },
          ),
        },
      ),
    );
  }
}
