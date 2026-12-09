import 'dart:async';
import 'dart:io';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/camera_card.dart';
import 'package:apparule/src/core/ui/camera_chrome.dart';
import 'package:apparule/src/core/ui/loading_state.dart';
import 'package:apparule/src/core/ui/media_action.dart';
import 'package:apparule/src/core/ui/media_overlay.dart';
import 'package:apparule/src/core/ui/shutter_button.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/video/clip_preview.dart';
import 'package:apparule/src/features/earnings/domain/payout.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_view_model.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/reels/presentation/reel_creator_state.dart';
import 'package:apparule/src/features/stories/presentation/story_states.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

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

class _ReelCameraState extends ConsumerState<_ReelCamera> {
  static const Duration _limit = Duration(seconds: 20);
  static const Duration _least = Duration(seconds: 3);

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
    _ticker?.cancel();
    unawaited(_service.release());
    super.dispose();
  }

  Future<void> _start() async {
    setState(() => _camera = _CameraState.starting);
    try {
      await _service.initialize(audio: true);
      if (mounted) setState(() => _camera = _CameraState.ready);
    } on CameraPermissionDeniedException {
      if (mounted) setState(() => _camera = _CameraState.denied);
    } on Object {
      if (mounted) setState(() => _camera = _CameraState.failed);
    }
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

  Future<void> _openSettings() async {
    try {
      await launchUrl(Uri.parse('app-settings:'));
    } on Object {
      return;
    }
  }

  static String _clock(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final card = StoryCard.of(context);
    final status = ref.watch(designerStatusProvider);
    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: Colors.black,
      body: StoryGround(
        child: Builder(
          builder: (context) {
            final m = StoryMetrics(context);
            if (status case AsyncError() when !status.hasValue) {
              return _takeover(
                card,
                m,
                StateMessage(
                  kind: StateMessageKind.error,
                  icon: LucideIcons.circleAlert,
                  title: l10n.deleteAccountLoadFailedTitle,
                  body: l10n.homeErrorBody,
                  actionLabel: l10n.homeTryAgain,
                  onAction: () => ref.invalidate(designerStatusProvider),
                ),
                close: MediaAction(
                  kind: MediaActionKind.close,
                  layout: MediaActionLayout.rail,
                  onPressed: _close,
                  semanticLabel: l10n.storyCloseLabel,
                ),
              );
            }
            if (status.value case DesignerStatus(enabled: false)) {
              return _takeover(
                card,
                m,
                StateMessage(
                  kind: StateMessageKind.empty,
                  icon: LucideIcons.lock,
                  title: l10n.reelDesignersOnlyTitle,
                  body: l10n.reelDesignersOnlyCamera,
                  actionLabel: l10n.settingsBecomeDesigner,
                  onAction: () =>
                      const DesignerOnboardingRoute().push<void>(context),
                ),
                close: card == null
                    ? MediaAction(
                        kind: MediaActionKind.close,
                        layout: MediaActionLayout.rail,
                        onPressed: _close,
                        semanticLabel: l10n.storyCloseLabel,
                      )
                    : null,
              );
            }
            if (_camera == _CameraState.failed ||
                _camera == _CameraState.denied) {
              final denied = _camera == _CameraState.denied;
              return _takeover(
                card,
                m,
                StateMessage(
                  kind: denied
                      ? StateMessageKind.empty
                      : StateMessageKind.error,
                  icon: denied ? LucideIcons.camera : LucideIcons.circleAlert,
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
                ),
                close: MediaAction(
                  kind: MediaActionKind.close,
                  layout: MediaActionLayout.rail,
                  onPressed: _close,
                  semanticLabel: l10n.storyCloseLabel,
                ),
              );
            }
            if (card == null) {
              return _stack(
                context,
                MediaQuery.sizeOf(context),
                m.top,
                bottomInset: m.ios ? 68 : 131,
              );
            }
            return CameraCard(portraitWidth: card.width, builder: _stack);
          },
        ),
      ),
    );
  }

  /// The error and no access takeover: [message] on a State Card centred on
  /// the window, [close] where the card's close sits.
  Widget _takeover(
    StoryCard? card,
    StoryMetrics m,
    Widget message, {
    Widget? close,
  }) {
    if (card == null) {
      return Stack(
        children: <Widget>[
          if (close != null) Positioned(left: 8, top: m.top + 4, child: close),
          Positioned(
            left: 0,
            right: 0,
            top: m.stateTop,
            child: Center(child: message),
          ),
        ],
      );
    }
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        if (close != null)
          Positioned(
            left: (card.window.width + card.width) / 2 - 52,
            top: card.blockTop + 18,
            child: close,
          ),
        Positioned(
          left: (card.window.width - StoryStateCard.width) / 2,
          top: 0,
          bottom: 0,
          width: StoryStateCard.width,
          child: Center(child: StoryStateCard(child: message)),
        ),
      ],
    );
  }

  Widget _stack(
    BuildContext context,
    Size size,
    double topInset, {
    double bottomInset = 68,
  }) {
    final l10n = context.l10n;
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
        if (!ready)
          Positioned(
            left: 0,
            right: 0,
            top: 390,
            child: LoadingState(
              label: l10n.storyCameraStarting,
              tone: LoadingTone.onMedia,
            ),
          ),
        CameraChrome(
          kind: CameraChromeKind.reel,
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
          tools: const <CreatorToolSpec>[
            CreatorToolSpec(
              icon: AppIcons.flash,
              label: 'Flash',
              onPressed: null,
            ),
            CreatorToolSpec(
              icon: AppIcons.timer,
              label: 'Timer',
              onPressed: null,
            ),
            CreatorToolSpec(
              icon: AppIcons.sparkles,
              label: 'Effects',
              onPressed: null,
            ),
            CreatorToolSpec(
              icon: AppIcons.shirt,
              label: 'Look',
              onPressed: null,
            ),
          ],
          modes: <String>[l10n.storyModeStory, l10n.storyModeReel],
          selectedMode: 1,
          onMode: (i) {
            if (i == 0) const StoryCreatorRoute().pushReplacement(context);
          },
          onClose: _close,
          onFlip: null,
          onGallery: () => unawaited(_pick()),
          elapsedLabel: _clock(_elapsed),
          limitLabel: _clock(_limit),
          hint: l10n.reelCaptureHint,
        ),
      ],
    );
  }
}
