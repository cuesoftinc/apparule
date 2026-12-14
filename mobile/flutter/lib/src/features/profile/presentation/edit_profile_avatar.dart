import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/upload_failure.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/radius_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/avatar_cropper.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/menu_item.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/upload_failure_text.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/feed/domain/media_refusal.dart';
import 'package:apparule/src/features/feed/presentation/composer_screen.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/edit_profile_view_model.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart'
    show UploadSource;
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The crop step of a new photo: opens it over [image] and gives the written
/// square file's path, or null when the person cancels. A provider so a test
/// can stand in for the full-screen step.
typedef AvatarCropFlow =
    Future<String?> Function(BuildContext context, ImageProvider<Object> image);

final Provider<AvatarCropFlow> avatarCropFlowProvider =
    Provider<AvatarCropFlow>(
      (ref) =>
          (context, image) => AvatarCropPage.show(context, image: image),
    );

/// What the person chose in the Change Photo sheet.
enum AvatarPhotoChoice { library, camera, remove }

/// Opens the Change Photo sheet. Remove Photo is offered only when the
/// account has a photo, and is the destructive row: choosing it is the
/// confirm. Take Photo is offered where the phone has a camera to ask for.
Future<AvatarPhotoChoice?> showAvatarPhotoSheet(
  BuildContext context, {
  required bool hasPhoto,
  bool? cameraOffered,
}) {
  final camera =
      cameraOffered ??
      (!kIsWeb &&
          (defaultTargetPlatform == TargetPlatform.iOS ||
              defaultTargetPlatform == TargetPlatform.android));
  return Sheet.show<AvatarPhotoChoice>(
    context,
    title: context.l10n.editProfilePhotoSheetTitle,
    bodyPadding: avatarPhotoSheetPadding,
    child: AvatarPhotoSheetBody(hasPhoto: hasPhoto, camera: camera),
  );
}

/// The Change Photo sheet as a seam: a test stands in for the modal route.
typedef AvatarPhotoSheetFlow =
    Future<AvatarPhotoChoice?> Function(
      BuildContext context, {
      required bool hasPhoto,
    });

final Provider<AvatarPhotoSheetFlow> avatarPhotoSheetFlowProvider =
    Provider<AvatarPhotoSheetFlow>((ref) => showAvatarPhotoSheet);

/// The padding the Change Photo sheet gives its rows.
const EdgeInsets avatarPhotoSheetPadding = EdgeInsets.symmetric(
  horizontal: AppSpaceTokens.s8,
  vertical: AppSpaceTokens.s4,
);

/// The rows of the Change Photo sheet.
class AvatarPhotoSheetBody extends StatelessWidget {
  const AvatarPhotoSheetBody({
    required this.hasPhoto,
    required this.camera,
    super.key,
  });

  final bool hasPhoto;
  final bool camera;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    void choose(AvatarPhotoChoice choice) => Navigator.of(context).pop(choice);
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        MenuItem(
          icon: AppIcons.image,
          label: l10n.editProfilePhotoLibrary,
          onPressed: () => choose(AvatarPhotoChoice.library),
        ),
        if (camera)
          MenuItem(
            icon: AppIcons.camera,
            label: l10n.editProfilePhotoCamera,
            onPressed: () => choose(AvatarPhotoChoice.camera),
          ),
        if (hasPhoto)
          MenuItem(
            icon: AppIcons.trash,
            label: l10n.editProfilePhotoRemove,
            kind: MenuItemKind.destructive,
            onPressed: () => choose(AvatarPhotoChoice.remove),
          ),
      ],
    );
  }
}

// The message the API client falls back to when the body carries none.
final RegExp _statusOnly = RegExp(r'^HTTP\s\d+$');

/// The sentence for a photo that did not go through: the API's own words when
/// it names why (the gate's refusal, a picture that is not square), the
/// plain "unavailable" when uploads are off, else a generic try again.
String avatarFailureMessage(
  BuildContext context,
  Object error, {
  required bool removing,
}) {
  final l10n = context.l10n;
  if (!removing) {
    // An upload reads through the one upload mapping (`uploadFailureOf`).
    final failure = uploadFailureOf(error);
    return switch (failure.kind) {
      UploadFailureKind.unknown => l10n.editProfilePhotoUploadFailed,
      UploadFailureKind.capability =>
        failure.serverMessage ?? l10n.editProfilePhotoUnavailable,
      UploadFailureKind.unavailable => l10n.editProfilePhotoUnavailable,
      _ => uploadFailureText(l10n, failure),
    };
  }
  final code = apiErrorCode(error);
  final status = switch (error) {
    ApiFailure(:final status) => status,
    DioException(:final response) => response?.statusCode,
    _ => null,
  };
  if (code == 'validation_failed' || MediaRefusal.codes.contains(code)) {
    final message = switch (error) {
      DioException(:final response) => _envelopeMessage(response?.data) ?? '',
      ApiFailure(:final message) => message,
      _ => '',
    };
    if (message.isNotEmpty && !_statusOnly.hasMatch(message)) return message;
  }
  if (code == 'capability_unavailable' || status == 503) {
    return l10n.editProfilePhotoUnavailable;
  }
  return removing
      ? l10n.editProfilePhotoRemoveFailed
      : l10n.editProfilePhotoUploadFailed;
}

String? _envelopeMessage(Object? body) {
  if (body is Map && body['error'] is Map) {
    final message = (body['error'] as Map)['message'];
    if (message is String) return message;
  }
  return null;
}

/// The photo on Edit Profile: the large avatar, centred, with the Change
/// Photo action under it (the way Instagram does it). A photo is saved the
/// moment it is chosen and cropped, apart from Save Changes: the avatar shows
/// the progress while it goes up, and a failure says why with Retry, leaving
/// the form as it was.
class EditProfileAvatar extends ConsumerStatefulWidget {
  const EditProfileAvatar({required this.profile, super.key});

  final Profile profile;

  @override
  ConsumerState<EditProfileAvatar> createState() => _EditProfileAvatarState();
}

enum _Phase { idle, uploading, removing, failed }

class _EditProfileAvatarState extends ConsumerState<EditProfileAvatar>
    with AutomaticKeepAliveClientMixin {
  _Phase _phase = _Phase.idle;
  String? _error;

  /// The cropped square waiting on its upload (kept for Retry).
  String? _pending;

  // A scrolled-off photo keeps its upload and its Retry.
  @override
  bool get wantKeepAlive => true;

  bool get _busy => _phase == _Phase.uploading || _phase == _Phase.removing;

  @override
  void dispose() {
    _discardPending();
    super.dispose();
  }

  void _discardPending() {
    final path = _pending;
    _pending = null;
    if (path != null) unawaited(AvatarCropController.discard(path));
  }

  Future<void> _change() async {
    final choice = await ref.read(avatarPhotoSheetFlowProvider)(
      context,
      hasPhoto: widget.profile.avatarUrl != null,
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case AvatarPhotoChoice.library:
        await _choose(camera: false);
      case AvatarPhotoChoice.camera:
        await _choose(camera: true);
      case AvatarPhotoChoice.remove:
        await _remove();
    }
  }

  Future<void> _choose({required bool camera}) async {
    final PickedMedia? picked;
    try {
      final picker = ref.read(mediaPickerServiceProvider);
      picked = camera
          ? await picker.takePhoto()
          : (await picker.pickImages(limit: 1)).firstOrNull;
    } on Object {
      if (mounted) {
        showAppToast(
          context,
          context.l10n.actionFailedToast,
          kind: ToastKind.error,
        );
      }
      return;
    }
    if (!mounted || picked == null) return;
    final l10n = context.l10n;
    if (!ComposerScreen.allowedTypes.contains(picked.mimeType)) {
      showAppToast(context, l10n.composerRejectedType, kind: ToastKind.error);
      return;
    }
    if (picked.sizeBytes > ComposerScreen.maxBytes) {
      showAppToast(context, l10n.composerRejectedSize, kind: ToastKind.error);
      return;
    }
    final path = await ref.read(avatarCropFlowProvider)(
      context,
      seedMediaImage(picked.url, width: ImageWidth.screen),
    );
    if (!mounted || path == null) return;
    _discardPending();
    _pending = path;
    await _upload();
  }

  Future<void> _upload() async {
    final path = _pending;
    if (path == null) return;
    setState(() {
      _phase = _Phase.uploading;
      _error = null;
    });
    try {
      await ref
          .read(editProfileViewModelProvider.notifier)
          .setAvatar(UploadSource(path));
      if (!mounted) return;
      _discardPending();
      setState(() => _phase = _Phase.idle);
      showAppToast(
        context,
        context.l10n.editProfilePhotoUpdated,
        kind: ToastKind.success,
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() {
        _phase = _Phase.failed;
        _error = avatarFailureMessage(context, error, removing: false);
      });
    }
  }

  Future<void> _remove() async {
    setState(() {
      _phase = _Phase.removing;
      _error = null;
    });
    _discardPending();
    try {
      await ref.read(editProfileViewModelProvider.notifier).removeAvatar();
      if (!mounted) return;
      setState(() => _phase = _Phase.idle);
      showAppToast(
        context,
        context.l10n.editProfilePhotoRemoved,
        kind: ToastKind.success,
      );
    } on Object catch (error) {
      if (!mounted) return;
      setState(() => _phase = _Phase.idle);
      showAppToast(
        context,
        avatarFailureMessage(context, error, removing: true),
        kind: ToastKind.error,
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final pending = _pending;
    // The chosen picture shows at once, under the sweep, then the saved
    // photo takes over.
    final image = _phase == _Phase.uploading && pending != null
        ? seedMediaImage(pending, width: ImageWidth.avatar)
        : seedMediaImageOrNull(
            _phase == _Phase.removing ? null : widget.profile.avatarUrl,
            width: ImageWidth.avatar,
          );
    const size = AvatarSize.s96;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Stack(
          alignment: Alignment.center,
          children: <Widget>[
            Avatar(name: widget.profile.displayName, size: size, image: image),
            // While a photo goes up or comes off, a skeleton sweep runs over
            // the avatar.
            if (_busy)
              SizedBox.square(
                dimension: size.dimension,
                child: const SkeletonFill(
                  tone: SkeletonTone.onMedia,
                  radius: AppRadiusTokens.full,
                ),
              ),
          ],
        ),
        const SizedBox(height: AppSpaceTokens.s4),
        AppTapArea(
          onPressed: _busy ? null : () => unawaited(_change()),
          radius: BorderRadius.circular(context.appRadii.md),
          semanticLabel: l10n.editProfileChangePhoto,
          builder: (context, state) => ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpaceTokens.s16,
                vertical: AppSpaceTokens.s12,
              ),
              child: Text(
                l10n.editProfileChangePhoto,
                style: type.bodyStrong.copyWith(color: colors.accentText),
              ),
            ),
          ),
        ),
        if (_phase == _Phase.uploading)
          Text(
            l10n.editProfilePhotoUploading,
            textAlign: TextAlign.center,
            style: type.caption.copyWith(color: colors.textSecondary),
          ),
        if (_phase == _Phase.failed) ...<Widget>[
          Semantics(
            liveRegion: true,
            child: Text(
              _error ?? l10n.editProfilePhotoUploadFailed,
              textAlign: TextAlign.center,
              style: type.caption.copyWith(color: colors.stateDanger),
            ),
          ),
          const SizedBox(height: AppSpaceTokens.s8),
          // The face is 36; the tap area is the 48 touch target.
          ButtonTouchTarget(
            child: Button(
              label: l10n.screenRetry,
              kind: ButtonKind.secondary,
              size: ButtonSize.sm,
              onPressed: () => unawaited(_upload()),
            ),
          ),
        ],
      ],
    );
  }
}
