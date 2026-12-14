import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:image_picker/image_picker.dart';

/// The platform photo picker (Android Photo Picker / iOS PHPicker via
/// the first-party `image_picker` plugin — pin flagged in pubspec.yaml).
/// Bound by the prod entrypoint only; dev/CI ride
/// `MediaPickerServiceFake` (the `CameraServiceLive` precedent).
class MediaPickerServiceLive implements MediaPickerService {
  MediaPickerServiceLive({ImagePicker? picker})
    : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  /// Every picked photo is shrunk on the phone to 2048 px on its long edge
  /// and re-encoded at quality 95 before it is uploaded (flows/vault.md §1,
  /// docs/flows/image-delivery.md): the gateway re-encodes to the same bound,
  /// so a 12 MP camera roll photo stops costing 3-5 MB of upload for nothing.
  /// 95, above the gateway's 90, keeps the second encode's loss small.
  /// The plugin bakes in the EXIF orientation as it re-encodes; the gateway
  /// strips what metadata is left. Measurement photos never come through
  /// here (CameraServiceLive).
  static const double maxEdge = 2048;
  static const int quality = 95;

  /// Extension fallback when the platform reports no MIME — the
  /// composer's type gate needs a value to compare against the ratified
  /// allow-list (unknown extensions surface as rejects, honestly).
  static const Map<String, String> _mimeByExtension = <String, String>{
    'jpg': 'image/jpeg',
    'jpeg': 'image/jpeg',
    'png': 'image/png',
    'webp': 'image/webp',
    'mp4': 'video/mp4',
    'mov': 'video/quicktime',
    'webm': 'video/webm',
  };

  @override
  Future<List<PickedMedia>> pickImages({required int limit}) async {
    // `pickMultiImage` limits are best-effort per platform — the
    // composer re-gates count regardless (the seam's documented
    // contract). `limit` must be ≥2 for the plugin; a single remaining
    // slot falls back to the single-image picker.
    final files = limit >= 2
        ? await _picker.pickMultiImage(
            limit: limit,
            maxWidth: maxEdge,
            maxHeight: maxEdge,
            imageQuality: quality,
          )
        : <XFile>[
            ?await _picker.pickImage(
              source: ImageSource.gallery,
              maxWidth: maxEdge,
              maxHeight: maxEdge,
              imageQuality: quality,
            ),
          ];
    return <PickedMedia>[
      for (final file in files)
        PickedMedia(
          url: file.path,
          sizeBytes: await file.length(),
          mimeType: file.mimeType ?? _mimeOf(file.path),
        ),
    ];
  }

  @override
  Future<PickedMedia?> takePhoto() async {
    final file = await _picker.pickImage(
      source: ImageSource.camera,
      maxWidth: maxEdge,
      maxHeight: maxEdge,
      imageQuality: quality,
    );
    if (file == null) return null;
    return PickedMedia(
      url: file.path,
      sizeBytes: await file.length(),
      mimeType: file.mimeType ?? _mimeOf(file.path),
    );
  }

  @override
  Future<PickedMedia?> pickMedia() async {
    final file = await _picker.pickMedia(
      maxWidth: maxEdge,
      maxHeight: maxEdge,
      imageQuality: quality,
    );
    if (file == null) return null;
    return PickedMedia(
      url: file.path,
      sizeBytes: await file.length(),
      mimeType: file.mimeType ?? _mimeOf(file.path),
    );
  }

  @override
  Future<PickedMedia?> pickVideo() async {
    final file = await _picker.pickVideo(source: ImageSource.gallery);
    if (file == null) return null;
    return PickedMedia(
      url: file.path,
      sizeBytes: await file.length(),
      mimeType: file.mimeType ?? _mimeOf(file.path),
    );
  }

  static String _mimeOf(String path) {
    final extension = path.split('.').last.toLowerCase();
    return _mimeByExtension[extension] ?? 'application/octet-stream';
  }
}
