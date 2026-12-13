import 'dart:async';
import 'dart:io';

import 'package:apparule/src/core/app_settings.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/media/latest_photo_service.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/posting_page.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/camera_card.dart';
import 'package:apparule/src/core/ui/camera_chrome.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/look_tag_chip.dart';
import 'package:apparule/src/core/ui/media_overlay.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/processing_card.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/shutter_button.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_row.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/money.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/core/video/clip_preview.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/stories/data/story_repository.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:apparule/src/features/stories/presentation/story_providers.dart';
import 'package:apparule/src/features/stories/presentation/story_states.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

enum _Stage { capture, edit, posting }

enum _CameraState { starting, ready, denied, failed }

enum _PostState { uploading, starting, checking, failed, gone }

/// The story creator: the Figma `Story Creator` Capture, Edit and Posting
/// frames in one flow. Capture shows the camera (or the gallery pick), Edit
/// holds the picture with its text line, tagged look and audience, and
/// Posting follows the file up and through the gate while the person may
/// already leave (the story lands with a toast). Loading, Error and No
/// Access are the Figma states of each step.
class StoryCreatorScreen extends ConsumerStatefulWidget {
  const StoryCreatorScreen({super.key});

  @override
  ConsumerState<StoryCreatorScreen> createState() => _StoryCreatorScreenState();
}

class _StoryCreatorScreenState extends ConsumerState<StoryCreatorScreen>
    with WidgetsBindingObserver {
  static const int _maxText = 80;

  _Stage _stage = _Stage.capture;
  _CameraState _camera = _CameraState.starting;
  bool _photoFailed = false;
  String? _path;

  /// A still of a recorded clip, for the thumbnails; null for a photo or a
  /// picked clip.
  String? _poster;
  static const Duration _clipLimit = Duration(seconds: 15);
  static const Duration _clipLeast = Duration(seconds: 1);
  Timer? _ticker;
  final Stopwatch _watch = Stopwatch();
  bool _recording = false;
  double _recorded = 0;
  String _text = '';
  bool _editingText = false;
  final TextEditingController _textController = TextEditingController();
  final FocusNode _textFocus = FocusNode();
  StoryAudience _audience = StoryAudience.followers;
  String? _lookPostId;
  String? _lookLabel;
  _PostState _post = _PostState.uploading;
  double _fraction = 0;
  bool _left = false;
  bool _cancelled = false;
  late final CameraService _cameraService;

  /// The newest photo for the gallery tile; null keeps the image glyph.
  Uint8List? _latestPhoto;
  bool _readingLatestPhoto = false;

  /// Whether the camera opened the microphone: only where the deployment
  /// takes clips, so a photo-only story never asks for it.
  bool _withSound = false;

  @override
  void initState() {
    super.initState();
    _cameraService = ref.read(cameraServiceProvider);
    WidgetsBinding.instance.addObserver(this);
    // The photo prompt follows the camera's own, never beside it.
    unawaited(_startCamera().whenComplete(_loadLatestPhoto));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The camera's own prompt resumes the app too; the first read waits.
    if (state == AppLifecycleState.resumed &&
        _camera != _CameraState.starting) {
      unawaited(_loadLatestPhoto());
    }
  }

  /// Fills the gallery tile with the newest photo. The first open asks for
  /// photo access once; later reads only check what the person gave, so a
  /// grant made in Settings shows without asking again. Denied, an empty
  /// library or a failed read leaves the image glyph.
  Future<void> _loadLatestPhoto() async {
    if (_readingLatestPhoto || !mounted) return;
    _readingLatestPhoto = true;
    try {
      final photos = ref.read(latestPhotoServiceProvider);
      final store = ref.read(persistenceServiceProvider);
      final LatestPhotoAccess access;
      if (await store.readStoryPhotoAccessAsked()) {
        access = await photos.status();
      } else {
        await store.writeStoryPhotoAccessAsked();
        access = await photos.request();
      }
      final thumbnail = access == LatestPhotoAccess.denied
          ? null
          : await photos.latestThumbnail();
      if (mounted && !listEquals(thumbnail, _latestPhoto)) {
        setState(() => _latestPhoto = thumbnail);
      }
    } on Object {
      if (mounted && _latestPhoto != null) {
        setState(() => _latestPhoto = null);
      }
    } finally {
      _readingLatestPhoto = false;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker?.cancel();
    _textController.dispose();
    _textFocus.dispose();
    unawaited(_cameraService.release());
    super.dispose();
  }

  Future<void> _startCamera() async {
    setState(() => _camera = _CameraState.starting);
    _withSound = ref.read(capabilitiesProvider).allows(Capability.uploadsVideo);
    try {
      await _cameraService.initialize(audio: _withSound);
      if (mounted) setState(() => _camera = _CameraState.ready);
    } on CameraPermissionDeniedException {
      if (mounted) setState(() => _camera = _CameraState.denied);
    } on Object {
      if (mounted) setState(() => _camera = _CameraState.failed);
    }
  }

  Future<void> _flipCamera() async {
    if (_recording) return;
    await _cameraService.flip();
    if (mounted) setState(() {});
  }

  void _close() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      const HomeRoute().go(context);
    }
  }

  Future<void> _shoot() async {
    try {
      final photo = await _cameraService.takePhoto();
      final file = File(
        '${Directory.systemTemp.path}/story-${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      await file.writeAsBytes(photo.bytes);
      _open(file.path);
    } on Object {
      if (mounted) setState(() => _camera = _CameraState.failed);
    }
  }

  /// False where the deployment takes no clips: a story is a photo.
  bool get _videoOn =>
      ref.read(capabilitiesProvider).allows(Capability.uploadsVideo);

  /// A hold records only where clips are taken and the camera opened with
  /// sound for them.
  bool get _recordsOn => _videoOn && _withSound;

  static String _clock(Duration d) =>
      '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

  Future<void> _shootIfReady() async {
    if (_camera == _CameraState.ready) await _shoot();
  }

  Future<void> _hold() async {
    final camera = _cameraService.recorder;
    if (!_recordsOn ||
        _camera != _CameraState.ready ||
        _recording ||
        camera == null) {
      return;
    }
    try {
      await camera.startVideo();
    } on Object {
      if (mounted) setState(() => _camera = _CameraState.failed);
      return;
    }
    _watch
      ..reset()
      ..start();
    if (!mounted) return;
    setState(() {
      _recording = true;
      _recorded = 0;
    });
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      final took = _watch.elapsed;
      if (took >= _clipLimit) {
        unawaited(_letGo());
      } else {
        setState(
          () => _recorded = took.inMilliseconds / _clipLimit.inMilliseconds,
        );
      }
    });
  }

  Future<void> _letGo() async {
    final camera = _cameraService.recorder;
    if (!_recording || camera == null) return;
    _ticker?.cancel();
    final took = _watch.elapsed;
    setState(() {
      _recording = false;
      _recorded = 0;
    });
    try {
      final clip = await camera.stopVideo();
      if (took < _clipLeast) return;
      if (!isVideoPath(clip.path)) {
        _open(clip.path);
        return;
      }
      final photo = await _cameraService.takePhoto();
      final still = File(
        '${Directory.systemTemp.path}/story-${DateTime.now().millisecondsSinceEpoch}.jpg',
      );
      await still.writeAsBytes(photo.bytes);
      _open(clip.path, poster: still.path);
    } on Object {
      if (mounted) setState(() => _camera = _CameraState.failed);
    }
  }

  Future<void> _pick() async {
    final picked = await ref.read(mediaPickerServiceProvider).pickMedia();
    if (picked == null || !mounted) return;
    if (isVideoPath(picked.url)) {
      if (!_videoOn) {
        showAppToast(
          context,
          Capability.uploadsVideo.unavailableTitle(context.l10n),
        );
        return;
      }
      final length = await clipLength(picked.url);
      if (!mounted) return;
      if (length == null) {
        setState(() => _camera = _CameraState.failed);
        return;
      }
      if (length > _clipLimit + const Duration(milliseconds: 500)) {
        showAppToast(
          context,
          context.l10n.storyClipTooLong,
          kind: ToastKind.error,
        );
        return;
      }
    }
    _open(picked.url);
  }

  void _open(String path, {String? poster}) {
    if (!mounted) return;
    setState(() {
      _path = path;
      _poster = poster;
      _photoFailed = false;
      _stage = _Stage.edit;
    });
  }

  Future<void> _pickLook() async {
    final posts = ref.read(postRepositoryProvider).homeFeed();
    final l10n = context.l10n;
    final chosen = await Sheet.show<Post>(
      context,
      title: l10n.storyLookTagLabel,
      child: Builder(
        builder: (context) => FutureBuilder<List<Post>>(
          future: posts,
          builder: (context, snapshot) {
            final data = snapshot.data;
            if (data == null) {
              return snapshot.hasError
                  ? const SizedBox.shrink()
                  : const SkeletonMenuRows();
            }
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                for (final post in data.where((p) => p.basePriceCents != null))
                  MenuItem(
                    icon: AppIcons.shirt,
                    label: _labelOf(post),
                    onPressed: () => Navigator.of(context).pop(post),
                  ),
              ],
            );
          },
        ),
      ),
    );
    if (chosen != null && mounted) {
      setState(() {
        _lookPostId = chosen.id;
        _lookLabel = _labelOf(chosen);
      });
    }
  }

  String _labelOf(Post post) {
    final caption = post.caption.trim();
    final name = caption.length > 24
        ? '${caption.substring(0, 24).trim()}…'
        : caption;
    final price = post.basePriceCents;
    final money = price == null
        ? null
        : formatMoney(price, currency: post.currency);
    return <String>[if (name.isNotEmpty) name, ?money].join(' · ');
  }

  Future<void> _publish() async {
    final path = _path;
    if (path == null) return;
    final repo = ref.read(storyRepositoryProvider);
    final container = ProviderScope.containerOf(context);
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    // Everyone goes out only while the account may still post there.
    final audience =
        ref.read(signedInViewerProvider).value?.canPostToEveryone ?? false
        ? _audience
        : StoryAudience.followers;
    setState(() {
      _stage = _Stage.posting;
      _post = _PostState.uploading;
      _fraction = 0;
      _left = false;
      _cancelled = false;
    });
    try {
      final item = await repo.post(
        mediaAsset: path,
        caption: _text.isEmpty ? null : _text,
        lookPostId: _lookPostId,
        audience: audience,
        onStage: (stage, fraction) {
          if (!mounted || _left) return;
          setState(() {
            _post = switch (stage) {
              StoryPostStage.uploading => _PostState.uploading,
              StoryPostStage.safetyStarting => _PostState.starting,
              StoryPostStage.checking => _PostState.checking,
            };
            if (fraction != null) _fraction = fraction;
          });
        },
      );
      if (_cancelled) {
        await repo.delete(item.id);
        return;
      }
      storiesChanged(container.invalidate);
      if (_left || !mounted) {
        if (messenger.mounted) {
          showAppToastOn(messenger, l10n.storyPostingCardTitle);
        }
      } else {
        _close();
      }
    } on Object catch (error) {
      if (_cancelled) return;
      if (_left || !mounted) {
        if (messenger.mounted) {
          showAppToastOn(
            messenger,
            l10n.storyPostFailedCard,
            kind: ToastKind.error,
          );
        }
        return;
      }
      setState(
        () => _post = isNoAccess(error) || isRateLimited(error)
            ? _PostState.gone
            : _PostState.failed,
      );
      _limitHit = isRateLimited(error);
    }
  }

  bool _limitHit = false;

  Future<void> _openSettings() => openAppSettings();

  @override
  Widget build(BuildContext context) => switch (_stage) {
    _Stage.capture => _capture(context),
    _Stage.edit => _edit(context),
    _Stage.posting => _posting(context),
  };

  // Capture ---------------------------------------------------------------

  /// A wide window in landscape keeps the 9:16 card; a portrait window is
  /// the viewfinder edge to edge, as on the phone (M-041).
  bool _wide(BuildContext context) =>
      AdaptiveMetrics.isLandscape(MediaQuery.sizeOf(context));

  /// The close in the shared on-media top bar, [top] under the screen edge.
  Widget _closeBar(double top, VoidCallback onPressed) => Positioned(
    left: 0,
    right: 0,
    top: top,
    child: AppHeader(
      style: AppHeaderStyle.onMedia,
      leading: AppCloseButton(
        onPressed: onPressed,
        semanticLabel: context.l10n.storyCloseLabel,
      ),
    ),
  );

  Widget _capture(BuildContext context) {
    final l10n = context.l10n;
    final m = StoryMetrics(context);
    final story = StoryCard.of(context);
    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: AppFixedColors.mediaBlack,
      body: StoryGround(
        dark: !_wide(context),
        child: Builder(
          builder: (context) {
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
                    : () => unawaited(_startCamera()),
              );
              // The camera keeps its window layout: the gallery and the
              // Reel mode still work without the camera.
              if (story != null && _wide(context)) {
                return _captureCard(context, message: message);
              }
              return Stack(
                children: <Widget>[
                  _closeBar(m.top, _close),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: m.stateTop,
                    child: Center(child: message),
                  ),
                ],
              );
            }
            if (story != null && _wide(context)) {
              // Landscape (Figma 1024:40666): the camera's own chrome inside
              // the 9:16 card, as on the phone, never around it at the far
              // window edges.
              return _captureCardInside(
                context,
                CameraWindowLayout.of(
                  MediaQuery.sizeOf(context),
                  MediaQuery.paddingOf(context),
                ),
              );
            }
            return _captureStack(
              context,
              MediaQuery.sizeOf(context),
              topInset: m.top,
            );
          },
        ),
      ),
    );
  }

  /// The camera on a medium or expanded window (C84): the 9:16 viewfinder
  /// card as tall as the window allows, the controls around it.
  Widget _captureCard(BuildContext context, {Widget? message}) {
    final layout = CameraWindowLayout.of(
      MediaQuery.sizeOf(context),
      MediaQuery.paddingOf(context),
    );
    final ready = message == null && _camera == _CameraState.ready;
    return Stack(
      children: <Widget>[
        if (ready)
          Positioned.fill(
            child: CameraWindowBackdrop(
              child: FittedBox(
                fit: BoxFit.cover,
                clipBehavior: Clip.hardEdge,
                child: SizedBox(
                  width: MediaQuery.sizeOf(context).width,
                  child: _cameraService.buildPreview(),
                ),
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
        Positioned.fromRect(
          rect: layout.card,
          child: ClipRRect(
            key: CameraWindowLayout.cardKey,
            borderRadius: BorderRadius.circular(CameraWindowLayout.radius),
            child: ColoredBox(
              color: context.appColors.overlayScrim,
              child: message != null
                  ? Center(child: message)
                  : _captureStack(
                      context,
                      layout.card.size,
                      topInset: 0,
                      window: layout,
                    ),
            ),
          ),
        ),
        Positioned.fill(child: _captureChrome(context, 0, window: layout)),
      ],
    );
  }

  /// The camera in an iPad landscape window: the card over the blurred
  /// scene with the phone's chrome drawn inside it.
  Widget _captureCardInside(BuildContext context, CameraWindowLayout layout) {
    final ready = _camera == _CameraState.ready;
    return Stack(
      children: <Widget>[
        if (ready)
          Positioned.fill(
            child: CameraWindowBackdrop(
              child: FittedBox(
                fit: BoxFit.cover,
                clipBehavior: Clip.hardEdge,
                child: SizedBox(
                  width: MediaQuery.sizeOf(context).width,
                  child: _cameraService.buildPreview(),
                ),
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
        Positioned.fromRect(
          rect: layout.card,
          child: ClipRRect(
            key: CameraWindowLayout.cardKey,
            borderRadius: BorderRadius.circular(CameraWindowLayout.radius),
            child: ColoredBox(
              color: context.appColors.overlayScrim,
              child: MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  size: layout.card.size,
                  padding: EdgeInsets.zero,
                  viewPadding: EdgeInsets.zero,
                ),
                child: Builder(
                  builder: (inner) => _captureStack(
                    inner,
                    layout.card.size,
                    topInset: AppSpaceTokens.s12,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// The camera preview, its fades and the Camera Chrome over [size]; with
  /// a [window] layout the chrome is drawn around the card instead.
  Widget _captureStack(
    BuildContext context,
    Size size, {
    required double topInset,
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
                child: _cameraService.buildPreview(),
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
        if (window == null) _captureChrome(context, topInset),
      ],
    );
  }

  /// The Story camera's chrome: over the viewfinder, or around the card
  /// with a [window] layout.
  Widget _captureChrome(
    BuildContext context,
    double topInset, {
    CameraWindowLayout? window,
  }) {
    final l10n = context.l10n;
    final m = StoryMetrics(context);
    final ready = _camera == _CameraState.ready;
    // Where the deployment takes no clips, nothing says a hold records.
    final video = ref.capabilityAllows(Capability.uploadsVideo) && _withSound;
    return CameraChrome(
      kind: CameraChromeKind.story,
      window: window,
      topInset: topInset,
      bottomInset: m.ios ? 68 : 131,
      shutter: GestureDetector(
        // No video: a long press records nothing; release takes the photo.
        onLongPressStart: (_) => unawaited(_hold()),
        onLongPressEnd: (_) =>
            unawaited(_recordsOn ? _letGo() : _shootIfReady()),
        onLongPressCancel: () => unawaited(_letGo()),
        child: AppShutterButton(
          onMedia: true,
          kind: _recording ? ShutterKind.video : ShutterKind.photo,
          recording: _recording,
          progress: _recorded,
          onPressed: ready ? () => unawaited(_shoot()) : null,
          semanticLabel: l10n.storyShutterLabel,
        ),
      ),
      tools: const <CreatorToolSpec>[],
      // The Reel mode only where the deployment takes Reels, which are
      // clips.
      modes: <String>[
        l10n.storyModeStory,
        if (ref.capabilityAllows(Capability.reels) &&
            ref.capabilityAllows(Capability.uploadsVideo))
          l10n.storyModeReel,
      ],
      selectedMode: 0,
      onMode: (i) {
        if (i == 1) {
          const ReelRecordRoute().pushReplacement(context);
        }
      },
      onClose: _close,
      onFlip: _cameraService.canFlip ? () => unawaited(_flipCamera()) : null,
      onGallery: () => unawaited(_pick()),
      galleryImage: _latestPhoto == null ? null : MemoryImage(_latestPhoto!),
      elapsedLabel: video ? _clock(_clipLimit * _recorded) : null,
      limitLabel: video ? _clock(_clipLimit) : null,
      hint: video ? l10n.storyCaptureHint : l10n.storyCapturePhotoHint,
    );
  }

  // Edit ------------------------------------------------------------------

  Widget _edit(BuildContext context) {
    final l10n = context.l10n;
    final m = StoryMetrics(context);
    final story = StoryCard.of(context);
    // On the iPad card the controls sit 10 under the card's top and the
    // bottom ones 24 higher than on the phone (the Figma Edit frames).
    final top = story != null ? 10.0 : m.top;
    final bump = story != null ? 24.0 : 0.0;
    // Everyone is the API's whole rule: a designer aged 18 and over.
    final everyone =
        ref.watch(signedInViewerProvider).value?.canPostToEveryone ?? false;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: AppFixedColors.mediaBlack,
      body: StoryGround(
        child: Builder(
          builder: (context) {
            final colors = context.appColors;
            final type = context.appType;
            final keyboard = MediaQuery.viewInsetsOf(context).bottom;
            if (_photoFailed && story != null) {
              final layout = CameraWindowLayout.of(
                MediaQuery.sizeOf(context),
                MediaQuery.paddingOf(context),
              );
              return Stack(
                children: <Widget>[
                  Positioned.fromRect(
                    rect: layout.card,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(StoryCard.radius),
                      child: ColoredBox(
                        color: colors.overlayScrim,
                        child: Center(
                          child: StoryStateCard(
                            maxWidth: layout.card.width - 32,
                            child: StateMessage(
                              kind: StateMessageKind.error,
                              icon: AppIcons.alertCircle,
                              title: l10n.storyPhotoErrorTitle,
                              body: l10n.storyPhotoErrorBody,
                              actionLabel: l10n.homeTryAgain,
                              onAction: _backToCapture,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  PositionedDirectional(
                    start: layout.margin - CameraWindowLayout.glyphInset,
                    top: layout.top,
                    child: AppCloseButton(
                      onPressed: _backToCapture,
                      semanticLabel: l10n.storyCloseLabel,
                    ),
                  ),
                ],
              );
            }
            if (_photoFailed) {
              return Stack(
                children: <Widget>[
                  _closeBar(m.top, _backToCapture),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: m.stateTop,
                    child: Center(
                      child: StateMessage(
                        kind: StateMessageKind.error,
                        icon: AppIcons.alertCircle,
                        title: l10n.storyPhotoErrorTitle,
                        body: l10n.storyPhotoErrorBody,
                        actionLabel: l10n.homeTryAgain,
                        onAction: _backToCapture,
                      ),
                    ),
                  ),
                ],
              );
            }
            final shadow = <Shadow>[
              Shadow(
                color: colors.overlayShadow,
                offset: const Offset(0, 1),
                blurRadius: 3,
              ),
            ];
            final lift = keyboard > 0 ? keyboard + 16 - 190 : 0.0;
            final edit = Stack(
              fit: StackFit.expand,
              children: <Widget>[
                if (isVideoPath(_path!))
                  ClipPreview(path: _path!)
                else
                  Image(
                    image: seedMediaImage(_path!),
                    fit: BoxFit.cover,
                    frameBuilder: (context, child, frame, sync) =>
                        frame == null && !sync
                        ? Padding(
                            padding: story != null
                                ? EdgeInsets.zero
                                : EdgeInsets.only(top: m.top + 60, bottom: 120),
                            child: const Skeleton(
                              kind: SkeletonKind.media,
                              tone: SkeletonTone.onMedia,
                            ),
                          )
                        : child,
                    errorBuilder: (context, error, stack) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) setState(() => _photoFailed = true);
                      });
                      return const SizedBox.shrink();
                    },
                  ),
                const Positioned(
                  left: 0,
                  right: 0,
                  top: 0,
                  height: 140,
                  child: MediaOverlay(kind: MediaOverlayKind.fadeTop),
                ),
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 320,
                  child: MediaOverlay(kind: MediaOverlayKind.fadeBottom),
                ),
                _closeBar(top, _backToCapture),
                PositionedDirectional(
                  end: 12,
                  top: top + 8,
                  child: Column(
                    spacing: AppSpaceTokens.s28,
                    children: <Widget>[
                      CreatorTool(
                        spec: CreatorToolSpec(
                          icon: AppIcons.type,
                          label: l10n.storyTextLabel,
                          onPressed: _startText,
                        ),
                      ),
                      CreatorTool(
                        spec: CreatorToolSpec(
                          icon: AppIcons.tryOn,
                          label: l10n.storyLookTagLabel,
                          active: _lookPostId != null,
                          onPressed: () => unawaited(_pickLook()),
                        ),
                      ),
                    ],
                  ),
                ),
                Positioned(
                  left: 16,
                  right: 16,
                  bottom: 190 + bump + (lift > 0 ? lift : 0),
                  child: _editingText
                      ? TextField(
                          controller: _textController,
                          focusNode: _textFocus,
                          maxLength: _maxText,
                          buildCounter:
                              (
                                context, {
                                required currentLength,
                                required isFocused,
                                maxLength,
                              }) => null,
                          style: type.bodyStrong.copyWith(
                            color: colors.textOnMedia,
                            shadows: shadow,
                          ),
                          cursorColor: colors.textOnMedia,
                          textInputAction: TextInputAction.done,
                          onSubmitted: (_) => _finishText(),
                          decoration: InputDecoration(
                            isCollapsed: true,
                            border: InputBorder.none,
                            hintText: l10n.storyAddText,
                            hintStyle: type.bodyStrong.copyWith(
                              color: colors.textOnMediaSoft,
                            ),
                          ),
                        )
                      : (_text.isEmpty
                            ? const SizedBox.shrink()
                            : Text(
                                _text,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: type.bodyStrong.copyWith(
                                  color: colors.textOnMedia,
                                  shadows: shadow,
                                ),
                              )),
                ),
                if (_lookLabel != null)
                  PositionedDirectional(
                    start: 16,
                    bottom: 132 + bump + (lift > 0 ? lift : 0),
                    child: LookTagChip(
                      label: _lookLabel!,
                      onPressed: () => unawaited(_pickLook()),
                    ),
                  ),
                PositionedDirectional(
                  start: 16,
                  bottom: (m.ios ? 68 : 60) + bump,
                  child: _AudienceChip(
                    label: !everyone || _audience == StoryAudience.followers
                        ? l10n.storyAudienceFollowers
                        : l10n.storyAudienceEveryone,
                    onPressed: everyone
                        ? () => setState(
                            () =>
                                _audience = _audience == StoryAudience.followers
                                ? StoryAudience.everyone
                                : StoryAudience.followers,
                          )
                        : null,
                  ),
                ),
                PositionedDirectional(
                  end: 28,
                  bottom: (m.ios ? 76 : 68) + bump,
                  child: _NextDisc(
                    label: l10n.storyPostLabel,
                    onPressed: () => unawaited(_publish()),
                  ),
                ),
              ],
            );
            if (story == null) return edit;
            // C84: the 9:16 card as tall as the window allows, the edit
            // tools in the left column under the close, the audience and
            // Post where the camera's shutter row was.
            final layout = CameraWindowLayout.of(
              MediaQuery.sizeOf(context),
              MediaQuery.paddingOf(context),
            );
            final card = layout.card;
            final tools = Column(
              spacing: AppSpaceTokens.s28,
              children: <Widget>[
                CreatorTool(
                  spec: CreatorToolSpec(
                    icon: AppIcons.type,
                    label: l10n.storyTextLabel,
                    onPressed: _startText,
                  ),
                ),
                CreatorTool(
                  spec: CreatorToolSpec(
                    icon: AppIcons.tryOn,
                    label: l10n.storyLookTagLabel,
                    active: _lookPostId != null,
                    onPressed: () => unawaited(_pickLook()),
                  ),
                ),
              ],
            );
            final audience = _AudienceChip(
              label: !everyone || _audience == StoryAudience.followers
                  ? l10n.storyAudienceFollowers
                  : l10n.storyAudienceEveryone,
              onPressed: everyone
                  ? () => setState(
                      () => _audience = _audience == StoryAudience.followers
                          ? StoryAudience.everyone
                          : StoryAudience.followers,
                    )
                  : null,
            );
            final next = _NextDisc(
              label: l10n.storyPostLabel,
              onPressed: () => unawaited(_publish()),
            );
            return Stack(
              children: <Widget>[
                if ((!isVideoPath(_path!) || _poster != null) && !_photoFailed)
                  Positioned.fill(
                    child: CameraWindowBackdrop(
                      child: Image(
                        image: seedMediaImage(_poster ?? _path!),
                        fit: BoxFit.cover,
                        excludeFromSemantics: true,
                      ),
                    ),
                  ),
                Positioned.fromRect(
                  rect: card,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(StoryCard.radius),
                    child: Stack(
                      fit: StackFit.expand,
                      children: <Widget>[
                        if (isVideoPath(_path!))
                          ClipPreview(path: _path!)
                        else
                          Image(
                            image: seedMediaImage(_path!),
                            fit: BoxFit.cover,
                            frameBuilder: (context, child, frame, sync) =>
                                frame == null && !sync
                                ? const Skeleton(
                                    kind: SkeletonKind.media,
                                    tone: SkeletonTone.onMedia,
                                  )
                                : child,
                            errorBuilder: (context, error, stack) {
                              WidgetsBinding.instance.addPostFrameCallback((_) {
                                if (mounted) {
                                  setState(() => _photoFailed = true);
                                }
                              });
                              return const SizedBox.shrink();
                            },
                          ),
                        const Positioned(
                          left: 0,
                          right: 0,
                          top: 0,
                          height: 140,
                          child: MediaOverlay(kind: MediaOverlayKind.fadeTop),
                        ),
                        const Positioned(
                          left: 0,
                          right: 0,
                          bottom: 0,
                          height: 320,
                          child: MediaOverlay(
                            kind: MediaOverlayKind.fadeBottom,
                          ),
                        ),
                        Positioned(
                          left: 16,
                          right: 16,
                          bottom: 96 + (lift > 0 ? lift : 0),
                          child: _editingText
                              ? TextField(
                                  controller: _textController,
                                  focusNode: _textFocus,
                                  maxLength: _maxText,
                                  buildCounter:
                                      (
                                        context, {
                                        required currentLength,
                                        required isFocused,
                                        maxLength,
                                      }) => null,
                                  style: type.bodyStrong.copyWith(
                                    color: colors.textOnMedia,
                                    shadows: shadow,
                                  ),
                                  cursorColor: colors.textOnMedia,
                                  textInputAction: TextInputAction.done,
                                  onSubmitted: (_) => _finishText(),
                                  decoration: InputDecoration(
                                    isCollapsed: true,
                                    border: InputBorder.none,
                                    hintText: l10n.storyAddText,
                                    hintStyle: type.bodyStrong.copyWith(
                                      color: colors.textOnMediaSoft,
                                    ),
                                  ),
                                )
                              : (_text.isEmpty
                                    ? const SizedBox.shrink()
                                    : Text(
                                        _text,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: type.bodyStrong.copyWith(
                                          color: colors.textOnMedia,
                                          shadows: shadow,
                                        ),
                                      )),
                        ),
                        if (_lookLabel != null)
                          PositionedDirectional(
                            start: 16,
                            bottom: 40 + (lift > 0 ? lift : 0),
                            child: LookTagChip(
                              label: _lookLabel!,
                              onPressed: () => unawaited(_pickLook()),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                // Landscape (Figma Story Creator iPad landscape, 1024:40666):
                // the controls sit inside the card, the close and tools at
                // its top left and the audience and Next along its foot,
                // never at the far window edges.
                PositionedDirectional(
                  start: layout.landscape
                      ? layout.card.left + AppSpaceTokens.s8
                      : layout.margin - CameraWindowLayout.glyphInset,
                  top: layout.landscape ? layout.card.top + top : layout.top,
                  child: Column(
                    spacing: AppSpaceTokens.s16,
                    children: <Widget>[
                      AppCloseButton(
                        onPressed: _backToCapture,
                        semanticLabel: l10n.storyCloseLabel,
                      ),
                      tools,
                    ],
                  ),
                ),
                if (layout.landscape)
                  PositionedDirectional(
                    start: layout.card.left + AppSpaceTokens.s16,
                    end:
                        layout.window.width -
                        layout.card.right +
                        AppSpaceTokens.s16,
                    bottom:
                        layout.window.height -
                        layout.card.bottom +
                        bump +
                        AppSpaceTokens.s8,
                    height: CameraWindowLayout.shutterRow,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[audience, next],
                    ),
                  )
                else
                  Positioned(
                    left: layout.margin - 4,
                    right: layout.margin - 4,
                    bottom: layout.bottom,
                    height: CameraWindowLayout.shutterRow,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[audience, next],
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }

  void _backToCapture() {
    setState(() {
      _stage = _Stage.capture;
      _path = null;
      _poster = null;
      _photoFailed = false;
    });
    unawaited(_loadLatestPhoto());
  }

  void _startText() {
    setState(() {
      _editingText = true;
      _textController.text = _text;
    });
    _textFocus.requestFocus();
  }

  void _finishText() {
    setState(() {
      _text = _textController.text.trim();
      _editingText = false;
    });
    _textFocus.unfocus();
  }

  // Posting ---------------------------------------------------------------

  Widget _posting(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final failed = _post == _PostState.failed;
    final wide = !context.windowClass.isCompact;
    if (_post == _PostState.gone) {
      final gone = StateMessage(
        kind: StateMessageKind.empty,
        icon: AppIcons.lock,
        title: l10n.storyPostingGoneTitle,
        body: _limitHit
            ? l10n.storyPostingLimitBody
            : l10n.storyPostingGoneBody,
        actionLabel: l10n.storyBackHome,
        onAction: () => const HomeRoute().go(context),
      );
      if (wide) {
        return AdaptivePostingState(
          title: l10n.storyPostingTitle,
          backLabel: l10n.storyBackLabel,
          onBack: _close,
          child: gone,
        );
      }
      return AppScreen(
        title: l10n.storyPostingTitle,
        backLabel: l10n.storyBackLabel,
        onBack: _close,
        body: Padding(
          padding: EdgeInsets.only(
            top: AppPlatform.resolve(context).isIos ? 162 : 219.5,
          ),
          child: Align(alignment: Alignment.topCenter, child: gone),
        ),
      );
    }
    final clipOnly = isVideoPath(_path!) && _poster == null;
    final image = clipOnly ? null : seedMediaImage(_poster ?? _path!);
    final action = Button(
      label: failed ? l10n.homeTryAgain : l10n.storyPostDone,
      kind: failed ? ButtonKind.primary : ButtonKind.secondary,
      expand: true,
      onPressed: failed
          ? () => unawaited(_publish())
          : () {
              _left = true;
              _close();
            },
    );
    final card = ProcessingCard(
      stage: failed
          ? ProcessingStage.failed
          : switch (_post) {
              _PostState.starting ||
              _PostState.checking => ProcessingStage.checking,
              _ => ProcessingStage.uploading,
            },
      title: l10n.storyPostingCardTitle,
      detail: failed
          ? l10n.storyPostFailedCard
          : switch (_post) {
              _PostState.starting => l10n.uploadSafetyStarting,
              _PostState.checking => l10n.storyChecking,
              _ => l10n.storyUploading((_fraction * 100).round()),
            },
      image: image,
      progress: _post == _PostState.checking || _post == _PostState.starting
          ? 1
          : _fraction,
      retryLabel: l10n.homeTryAgain,
      onRetry: () => unawaited(_publish()),
      onCancel: failed ? null : () => setState(_backToEdit),
      cancelLabel: l10n.storyPostCancel,
    );
    Widget note(TextAlign align) => Text(
      failed ? l10n.storyPostFailedNote : l10n.storyPostNote,
      textAlign: align,
      style: type.caption.copyWith(
        color: failed ? colors.stateDanger : colors.textSecondary,
      ),
    );
    if (wide) {
      return AdaptivePostingPage(
        title: l10n.storyPostingTitle,
        backLabel: l10n.storyBackLabel,
        onBack: () => setState(_backToEdit),
        media: clipOnly
            ? ClipPreview(path: _path!)
            : Image(
                image: image!,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
              ),
        card: card,
        note: note(TextAlign.start),
        action: action,
      );
    }
    return AppScreen(
      title: l10n.storyPostingTitle,
      backLabel: l10n.storyBackLabel,
      onBack: () => setState(_backToEdit),
      actions: <Widget>[action],
      actionPlacement: AppActionPlacement.endOfContent,
      body: Builder(
        builder: (context) => SingleChildScrollView(
          padding: appScrollPadding(
            context,
            const EdgeInsets.fromLTRB(
              AppSpaceTokens.s16,
              AppSpaceTokens.s40,
              AppSpaceTokens.s16,
              0,
            ),
          ),
          child: Column(
            children: <Widget>[
              Center(
                child: AppPhoto(
                  image: image,
                  width: 118,
                  height: 148,
                  radius: context.appRadii.sm,
                  child: clipOnly ? ClipPreview(path: _path!) : null,
                ),
              ),
              const SizedBox(height: AppSpaceTokens.s24),
              card,
              const SizedBox(height: AppSpaceTokens.s16),
              note(TextAlign.center),
              const AppScreenTail(),
            ],
          ),
        ),
      ),
    );
  }

  void _backToEdit() {
    _cancelled = true;
    _stage = _Stage.edit;
  }
}

/// The 40 px raised disc with a chevron that posts the story; it sits on
/// the story, so it keeps the Dark fill in both themes.
class _NextDisc extends StatelessWidget {
  const _NextDisc({required this.onPressed, required this.label});

  final VoidCallback onPressed;
  final String label;

  @override
  Widget build(BuildContext context) {
    const colors = AppColors.dark;
    return SizedBox.square(
      dimension: 44,
      child: AppTapArea(
        onPressed: onPressed,
        radius: BorderRadius.circular(context.appRadii.full),
        semanticLabel: label,
        builder: (context, state) => SizedBox.square(
          dimension: 44,
          child: Center(
            child: Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: colors.bgRaised,
                shape: BoxShape.circle,
              ),
              child: Icon(
                AppIcons.chevronRight,
                size: AppIconTokens.md,
                color: colors.textOnMedia,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The accent audience pill: Followers, or Everyone for an adult designer.
class _AudienceChip extends StatelessWidget {
  const _AudienceChip({required this.label, required this.onPressed});

  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return AppTapArea(
      onPressed: onPressed,
      dim: false,
      radius: BorderRadius.circular(context.appRadii.full),
      semanticLabel: label,
      builder: (context, state) => ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        child: Center(
          widthFactor: 1,
          heightFactor: 1,
          child: Container(
            height: 32,
            padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s12),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: colors.accentDefault,
              borderRadius: BorderRadius.circular(context.appRadii.full),
            ),
            child: Text(
              label,
              style: context.appType.label.copyWith(color: colors.textOnAccent),
            ),
          ),
        ),
      ),
    );
  }
}
