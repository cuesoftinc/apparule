import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/whole_picture.dart';
import 'package:material_ui/material_ui.dart';

/// FocusPhoto — a cover-fitted photo that keeps its subject in frame when
/// its box is wider than the picture: the iPad covers, bands and tiles of
/// fashion photos, where a centred crop shows a torso or a sleeve. The
/// Raised fill shows until the picture decodes, as [AppPhoto]'s does.
///
/// Once the picture's own size is known, a box so much wider than the
/// photo that the crop would keep less than [leastKeptHeight] of its height
/// shows the photo whole over a soft fill of itself ([WholePicture])
/// instead: no single alignment keeps both a face and a garment in such a
/// band, whatever the pose.
class FocusPhoto extends StatefulWidget {
  const FocusPhoto({
    required this.image,
    this.alignment = FocusPhoto.head,
    super.key,
  });

  /// A person standing in a portrait photo: the head sits in the top tenth,
  /// so a wide crop keeps the top of the picture.
  static const Alignment head = Alignment(0, -0.9);

  /// The least share of the photo's height a crop keeps; a wider box shows
  /// the photo whole.
  static const double leastKeptHeight = 0.3;

  /// The share of a photo of [picture] size's height a cover crop to [box]
  /// keeps.
  static double keptHeight(Size picture, Size box) {
    if (picture.isEmpty || box.isEmpty) return 1;
    final scale = box.width / picture.width > box.height / picture.height
        ? box.width / picture.width
        : box.height / picture.height;
    return box.height / scale / picture.height;
  }

  final ImageProvider<Object>? image;
  final Alignment alignment;

  @override
  State<FocusPhoto> createState() => _FocusPhotoState();
}

class _FocusPhotoState extends State<FocusPhoto> {
  ImageStream? _stream;
  ImageStreamListener? _listener;
  Size? _picture;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(FocusPhoto old) {
    super.didUpdateWidget(old);
    if (old.image != widget.image) {
      _picture = null;
      _resolve();
    }
  }

  void _resolve() {
    final image = widget.image;
    final stream = image?.resolve(createLocalImageConfiguration(context));
    if (stream?.key == _stream?.key) return;
    _stop();
    if (stream == null) return;
    final listener = ImageStreamListener(
      (info, _) {
        final size = Size(
          info.image.width.toDouble(),
          info.image.height.toDouble(),
        );
        info.dispose();
        if (mounted && size != _picture) setState(() => _picture = size);
      },
      onError: (error, stack) {},
    );
    _stream = stream..addListener(listener);
    _listener = listener;
  }

  void _stop() {
    final listener = _listener;
    if (listener != null) _stream?.removeListener(listener);
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final picture = widget.image;
    if (picture == null) {
      return ColoredBox(
        color: context.appColors.bgRaised,
        child: const SizedBox.expand(),
      );
    }
    return LayoutBuilder(
      builder: (context, box) {
        final size = _picture;
        if (size != null &&
            box.hasBoundedWidth &&
            box.hasBoundedHeight &&
            FocusPhoto.keptHeight(size, box.biggest) <
                FocusPhoto.leastKeptHeight) {
          return WholePicture(image: picture);
        }
        return ColoredBox(
          color: context.appColors.bgRaised,
          child: Image(
            image: picture,
            fit: BoxFit.cover,
            alignment: widget.alignment,
            width: double.infinity,
            height: double.infinity,
            excludeFromSemantics: true,
            frameBuilder: (context, child, frame, synchronous) =>
                frame == null && !synchronous ? const SkeletonFill() : child,
            errorBuilder: (context, error, stack) => const SizedBox.shrink(),
          ),
        );
      },
    );
  }
}
