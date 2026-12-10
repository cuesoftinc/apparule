import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// Opens the photos of a chat message full screen at [initial]: pinch to
/// zoom, swipe between photos, tap the close button to leave.
Future<void> showPhotoViewer(
  BuildContext context, {
  required List<ImageProvider<Object>> photos,
  int initial = 0,
}) => Navigator.of(context, rootNavigator: true).push<void>(
  PageRouteBuilder<void>(
    transitionDuration: context.reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 180),
    reverseTransitionDuration: context.reduceMotion
        ? Duration.zero
        : const Duration(milliseconds: 140),
    pageBuilder: (context, animation, secondary) => FadeTransition(
      opacity: animation,
      child: PhotoViewer(photos: photos, initial: initial),
    ),
  ),
);

/// The full-screen photo page behind [showPhotoViewer].
class PhotoViewer extends StatefulWidget {
  const PhotoViewer({required this.photos, this.initial = 0, super.key});

  final List<ImageProvider<Object>> photos;
  final int initial;

  @override
  State<PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<PhotoViewer> {
  late final PageController _pages = PageController(
    initialPage: widget.initial,
  );
  late int _index = widget.initial;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return Scaffold(
      backgroundColor: AppFixedColors.mediaBlack,
      body: Stack(
        children: <Widget>[
          PageView.builder(
            key: const ValueKey<String>('photo-viewer-pages'),
            controller: _pages,
            itemCount: widget.photos.length,
            onPageChanged: (i) => setState(() => _index = i),
            itemBuilder: (context, i) => InteractiveViewer(
              maxScale: 4,
              child: Center(
                child: Image(image: widget.photos[i], fit: BoxFit.contain),
              ),
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(AppSpaceTokens.s8),
              child: Row(
                children: <Widget>[
                  AppIconButton(
                    icon: AppIcons.close,
                    size: AppIconButtonSize.l,
                    style: AppIconButtonStyle.glass,
                    semanticLabel: l10n.chatPhotoViewerClose,
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                  const Spacer(),
                  if (widget.photos.length > 1)
                    Text(
                      l10n.chatPhotoIndex(_index + 1, widget.photos.length),
                      style: const TextStyle(color: AppFixedColors.mediaWhite),
                    ),
                  const Spacer(),
                  const SizedBox(width: 44),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
