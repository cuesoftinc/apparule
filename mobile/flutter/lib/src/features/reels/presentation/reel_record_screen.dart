import 'dart:async';
import 'dart:io';

import 'package:apparule/src/core/app_settings.dart';
import 'package:apparule/src/core/data/upload_gate_warmer.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/blurred_backdrop.dart';
import 'package:apparule/src/core/ui/camera_card.dart';
import 'package:apparule/src/core/ui/camera_chrome.dart';
import 'package:apparule/src/core/ui/camera_gallery_photo.dart';
import 'package:apparule/src/core/ui/creator_layouts.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/media_overlay.dart';
import 'package:apparule/src/core/ui/shutter_button.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/video/clip_preview.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_view_model.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/reels/presentation/reel_creator_state.dart';
import 'package:apparule/src/features/stories/presentation/story_states.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

enum _CameraState { starting, ready, denied, failed }

/// The Reel recorder (Figma `Reel Creator · Record`): the camera in a card
/// on the dark ground, hold the shutter to record up to 20 s (ruling C64).
/// Loading is the camera starting, Error the camera that would not open, No
/// Access an account that is not a designer. The same screen on every window.
class ReelRecordScreen extends StatelessWidget {
  const ReelRecordScreen({super.key});

  @override
  Widget build(BuildContext context) => const _ReelCamera();
}

class _ReelCamera extends ConsumerStatefulWidget {
  const _ReelCamera();

  @override
  ConsumerState<_ReelCamera> createState() => _ReelCameraState();
}

class _ReelCameraState extends ConsumerState<_ReelCamera>
    with WidgetsBindingObserver, CameraGalleryPhoto {
  static const Duration _limit = Duration(seconds: 20);
  static const Duration _least = Duration(seconds: 3);

  @override
  bool get cameraStarting => _camera == _CameraState.starting;

  _CameraState _camera = _CameraState.starting;
  late final CameraService _service;
  Timer? _ticker;

  /// The recorder starting; a release waits for it before stopping.
  Future<void>? _starting;
  Stopwatch? _watch;
  Duration _elapsed = Duration.zero;
  bool _recording = false;

  /// The camera was asked to open (the account is a designer).
  bool _asked = false;

  @override
  void initState() {
    super.initState();
    _service = ref.read(cameraServiceProvider);
    ref.read(uploadGateWarmerProvider).warm();
    startLatestPhoto();
    // The camera opens once `GET /me` says the account is a designer.
    ref.listenManual<AsyncValue<DesignerStatus>>(designerStatusProvider, (
      _,
      next,
    ) {
      if (!_asked && (next.value?.enabled ?? false)) {
        _asked = true;
        unawaited(_start());
      }
    }, fireImmediately: true);
  }

  @override
  void dispose() {
    stopLatestPhoto();
    _ticker?.cancel();
    unawaited(_service.release(owner: this));
    super.dispose();
  }

  Future<void> _start() async {
    setState(() => _camera = _CameraState.starting);
    try {
      await _service.initialize(audio: true, owner: this);
      if (mounted) setState(() => _camera = _CameraState.ready);
    } on CameraPermissionDeniedException {
      if (mounted) setState(() => _camera = _CameraState.denied);
    } on Object {
      if (mounted) setState(() => _camera = _CameraState.failed);
    }
    // The photo prompt follows the camera's own, never beside it.
    unawaited(loadLatestPhoto());
  }

  Future<void> _flipCamera() async {
    if (_recording) return;
    await _service.flip();
    if (mounted) setState(() {});
  }

  void _close() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      const HomeRoute().go(context);
    }
  }

  void _hold() {
    if (_camera != _CameraState.ready || _recording) return;
    _watch = Stopwatch()..start();
    final camera = _service.recorder;
    if (camera != null) {
      _starting = camera.startVideo().catchError((Object _) {
        if (mounted) setState(() => _camera = _CameraState.failed);
      });
    }
    setState(() {
      _recording = true;
      _elapsed = Duration.zero;
    });
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (timer) {
      final ticked = Duration(milliseconds: timer.tick * 100);
      final now = _watch!.elapsed > ticked ? _watch!.elapsed : ticked;
      if (now >= _limit) {
        unawaited(_release());
      } else {
        setState(() => _elapsed = now);
      }
    });
  }

  Future<void> _release() async {
    if (!_recording) return;
    final took = _elapsed > _watch!.elapsed ? _elapsed : _watch!.elapsed;
    _ticker?.cancel();
    _watch?.stop();
    setState(() {
      _recording = false;
      _elapsed = Duration.zero;
    });
    final camera = _service.recorder;
    if (took < _least) {
      // The camera was recording: stop it and drop the clip,
      // or the next hold fails.
      if (camera != null) {
        try {
          await _starting;
          await camera.stopVideo();
        } on Object {
          if (mounted) setState(() => _camera = _CameraState.failed);
          return;
        }
      }
      if (!mounted) return;
      showAppToast(context, context.l10n.reelTooShort, kind: ToastKind.error);
      return;
    }
    final clip = took > _limit ? _limit : took;
    try {
      if (camera != null) {
        await _starting;
        final recorded = await camera.stopVideo();
        if (!isVideoPath(recorded.path)) {
          _open(recorded.path, clip);
          return;
        }
        // The poster still is the shot at the end of the recording.
        final still = await _still();
        _open(still, clip, video: recorded.path);
        return;
      }
      _open(await _still(), clip);
    } on Object {
      if (mounted) setState(() => _camera = _CameraState.failed);
    }
  }

  Future<String> _still() async {
    final photo = await _service.takePhoto();
    final file = File(
      '${Directory.systemTemp.path}/reel-${DateTime.now().millisecondsSinceEpoch}.jpg',
    );
    await file.writeAsBytes(photo.bytes);
    return file.path;
  }

  Future<void> _pick() async {
    final picked = await ref.read(mediaPickerServiceProvider).pickVideo();
    if (picked == null || !mounted) return;
    if (!isVideoPath(picked.url)) {
      _open(picked.url, const Duration(seconds: 15));
      return;
    }
    final length = await clipLength(picked.url);
    if (!mounted) return;
    if (length == null) {
      setState(() => _camera = _CameraState.failed);
    } else if (length > _limit + const Duration(milliseconds: 500)) {
      showAppToast(context, context.l10n.reelTooLong, kind: ToastKind.error);
    } else if (length < _least) {
      showAppToast(context, context.l10n.reelTooShort, kind: ToastKind.error);
    } else {
      _open(null, length, video: picked.url);
    }
  }

  void _open(String? poster, Duration clip, {String? video}) {
    if (!mounted) return;
    ref.read(reelPostProvider.notifier).cancel();
    ref.read(reelDraftProvider.notifier).draft = ReelDraft(
      poster: poster,
      video: video,
      clip: clip,
    );
    unawaited(const ReelDetailsRoute().push<void>(context));
  }

  Future<void> _openSettings() => openAppSettings();

  /// A wide window in landscape keeps the 9:16 card; a portrait window is
  /// the viewfinder edge to edge, as on the phone (M-041).
  bool _wide(BuildContext context) =>
      AdaptiveMetrics.isLandscape(MediaQuery.sizeOf(context));

  static String _clock(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final card = StoryCard.of(context);
    final status = ref.watch(designerStatusProvider);
    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: AppFixedColors.mediaBlack,
      body: StoryGround(
        dark: !_wide(context),
        child: Builder(
          builder: (context) {
            final m = StoryMetrics(context);
            if (status case AsyncError() when !status.hasValue) {
              return _takeover(
                m,
                StateMessage(
                  kind: StateMessageKind.error,
                  icon: AppIcons.alertCircle,
                  title: l10n.deleteAccountLoadFailedTitle,
                  body: l10n.homeErrorBody,
                  actionLabel: l10n.homeTryAgain,
                  onAction: () => ref.invalidate(designerStatusProvider),
                ),
                close: AppCloseButton(
                  onPressed: _close,
                  semanticLabel: l10n.storyCloseLabel,
                ),
              );
            }
            // `GET /me` says the account is not a designer.
            final notDesigner = status.value?.enabled == false;
            if (notDesigner && card != null) {
              return DesignerGatePage(
                title: l10n.reelDesignersOnlyTitle,
                body: l10n.reelDesignersOnlyCamera,
                actionLabel: l10n.settingsBecomeDesigner,
                onAction: () =>
                    const DesignerOnboardingRoute().push<void>(context),
                onClose: _close,
              );
            }
            if (notDesigner) {
              return _takeover(
                m,
                StateMessage(
                  kind: StateMessageKind.empty,
                  icon: AppIcons.lock,
                  title: l10n.reelDesignersOnlyTitle,
                  body: l10n.reelDesignersOnlyCamera,
                  actionLabel: l10n.settingsBecomeDesigner,
                  onAction: () =>
                      const DesignerOnboardingRoute().push<void>(context),
                ),
                close: AppCloseButton(
                  onPressed: _close,
                  semanticLabel: l10n.storyCloseLabel,
                ),
              );
            }
            if (_camera == _CameraState.failed ||
                _camera == _CameraState.denied) {
              final denied = _camera == _CameraState.denied;
              final message = StateMessage(
                kind: denied ? StateMessageKind.empty : StateMessageKind.error,
                icon: denied ? AppIcons.camera : AppIcons.alertCircle,
                title: denied
                    ? l10n.storyCameraDeniedTitle
                    : l10n.storyCameraErrorTitle,
                body: denied
                    ? l10n.storyCameraDeniedBody
                    : l10n.storyCameraErrorBody,
                actionLabel: denied
                    ? l10n.storyOpenSettings
                    : l10n.homeTryAgain,
                onAction: denied
                    ? () => unawaited(_openSettings())
                    : () => unawaited(_start()),
              );
              // The camera keeps its window layout: the gallery and the
              // Story mode still work without the camera.
              if (card != null && _wide(context)) {
                return _window(context, message: message);
              }
              return _takeover(
                m,
                message,
                close: AppCloseButton(
                  onPressed: _close,
                  semanticLabel: l10n.storyCloseLabel,
                ),
              );
            }
            if (card == null || !_wide(context)) {
              return _stack(
                context,
                MediaQuery.sizeOf(context),
                m.top,
                bottomInset: m.ios ? 68 : 131,
              );
            }
            return _window(context);
          },
        ),
      ),
    );
  }

  /// The phone's error and no access takeover: [message] centred under the
  /// status bar, [close] at the top left.
  Widget _takeover(StoryMetrics m, Widget message, {Widget? close}) => Stack(
    children: <Widget>[
      if (close != null)
        Positioned(
          left: 0,
          right: 0,
          top: m.top,
          child: AppHeader(style: AppHeaderStyle.onMedia, leading: close),
        ),
      Positioned(
        left: 0,
        right: 0,
        top: m.stateTop,
        child: Center(child: message),
      ),
    ],
  );

  /// The camera on a medium or expanded window (C84): the 9:16 viewfinder
  /// card as tall as the window allows, the controls around it; [message]
  /// stands in the card when the camera cannot start.
  Widget _window(BuildContext context, {Widget? message}) {
    final layout = CameraWindowLayout.of(
      MediaQuery.sizeOf(context),
      MediaQuery.paddingOf(context),
    );
    final colors = context.appColors;
    return Stack(
      children: <Widget>[
        if (message == null && _camera == _CameraState.ready)
          Positioned.fill(
            child: BlurredBackdrop(
              child: FittedBox(
                fit: BoxFit.cover,
                clipBehavior: Clip.hardEdge,
                child: SizedBox(
                  width: MediaQuery.sizeOf(context).width,
                  child: _service.buildPreview(),
                ),
              ),
            ),
          ),
        Positioned.fromRect(
          rect: layout.card,
          child: ClipRRect(
            key: CameraWindowLayout.cardKey,
            borderRadius: BorderRadius.circular(CameraWindowLayout.radius),
            child: ColoredBox(
              color: colors.overlayScrim,
              child: message != null
                  ? Center(child: message)
                  // Landscape (Figma 1024:40666): the phone's chrome
                  // inside the card, never around it at the window edges.
                  : layout.landscape
                  ? MediaQuery(
                      data: MediaQuery.of(context).copyWith(
                        size: layout.card.size,
                        padding: EdgeInsets.zero,
                        viewPadding: EdgeInsets.zero,
                      ),
                      child: Builder(
                        builder: (inner) => _stack(
                          inner,
                          layout.card.size,
                          AppSpaceTokens.s12,
                          bottomInset: AppSpaceTokens.s24,
                        ),
                      ),
                    )
                  : _stack(context, layout.card.size, 0, window: layout),
            ),
          ),
        ),
        if (message != null || !layout.landscape)
          Positioned.fill(child: _chrome(context, 0, window: layout)),
      ],
    );
  }

  Widget _stack(
    BuildContext context,
    Size size,
    double topInset, {
    double bottomInset = 68,
    CameraWindowLayout? window,
  }) {
    final ready = _camera == _CameraState.ready;
    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        if (ready)
          ClipRect(
            child: FittedBox(
              fit: BoxFit.cover,
              child: SizedBox(
                width: size.width,
                child: _service.buildPreview(),
              ),
            ),
          )
        else if (_camera == _CameraState.starting)
          Positioned.fill(
            child: Semantics(
              liveRegion: true,
              label: context.l10n.storyCameraStarting,
              child: const SkeletonFill(tone: SkeletonTone.onMedia),
            ),
          ),
        const Positioned(
          left: 0,
          right: 0,
          top: 0,
          height: 140,
          child: MediaOverlay(kind: MediaOverlayKind.fadeTop),
        ),
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: size.height - 372,
          child: const MediaOverlay(kind: MediaOverlayKind.fadeBottom),
        ),
        if (window == null)
          _chrome(context, topInset, bottomInset: bottomInset),
      ],
    );
  }

  /// The Reel camera's chrome: over the viewfinder, or around the card with
  /// a [window] layout.
  Widget _chrome(
    BuildContext context,
    double topInset, {
    double bottomInset = 68,
    CameraWindowLayout? window,
  }) {
    final l10n = context.l10n;
    final ready = _camera == _CameraState.ready;
    return CameraChrome(
      kind: CameraChromeKind.reel,
      window: window,
      topInset: topInset,
      bottomInset: bottomInset,
      shutter: Listener(
        onPointerDown: (_) => _hold(),
        onPointerUp: (_) => unawaited(_release()),
        onPointerCancel: (_) => unawaited(_release()),
        child: AppShutterButton(
          onMedia: true,
          kind: ShutterKind.video,
          recording: _recording,
          progress: _elapsed.inMilliseconds / _limit.inMilliseconds,
          onPressed: ready ? () {} : null,
          semanticLabel: l10n.reelShutterLabel,
        ),
      ),
      tools: const <CreatorToolSpec>[],
      modes: <String>[l10n.storyModeStory, l10n.storyModeReel],
      selectedMode: 1,
      onMode: (i) {
        if (i == 0) const StoryCreatorRoute().pushReplacement(context);
      },
      onClose: _close,
      onFlip: _service.canFlip ? () => unawaited(_flipCamera()) : null,
      onGallery: () => unawaited(_pick()),
      galleryImage: galleryImage,
      elapsedLabel: _clock(_elapsed),
      limitLabel: _clock(_limit),
      hint: l10n.reelCaptureHint,
    );
  }
}
