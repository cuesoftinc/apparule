import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:material_ui/material_ui.dart';

/// One picture of the full-screen viewer with its title.
class ViewerPicture {
  const ViewerPicture({required this.title, this.imageUrl});

  final String title;
  final String? imageUrl;
}

/// Opens [pictures] full screen at [initial]: swipe between them, Close
/// to leave.
Future<void> showPortfolioViewer(
  BuildContext context, {
  required List<ViewerPicture> pictures,
  required int initial,
}) => Navigator.of(context, rootNavigator: true).push<void>(
  PageRouteBuilder<void>(
    pageBuilder: (context, animation, secondary) =>
        PortfolioViewer(pictures: pictures, initial: initial),
    transitionsBuilder: (context, animation, secondary, child) =>
        FadeTransition(opacity: animation, child: child),
  ),
);

class PortfolioViewer extends StatefulWidget {
  const PortfolioViewer({
    required this.pictures,
    required this.initial,
    super.key,
  });

  final List<ViewerPicture> pictures;
  final int initial;

  @override
  State<PortfolioViewer> createState() => _PortfolioViewerState();
}

class _PortfolioViewerState extends State<PortfolioViewer> {
  late final PageController _controller = PageController(
    initialPage: widget.initial,
  );
  late int _page = widget.initial;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final pictures = widget.pictures;
    return Scaffold(
      backgroundColor: colors.bgGround,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          PageView.builder(
            controller: _controller,
            itemCount: pictures.length,
            onPageChanged: (page) => setState(() => _page = page),
            itemBuilder: (context, index) => Semantics(
              image: true,
              label: pictures[index].title,
              child: AppPhoto(
                image: seedMediaImageOrNull(
                  pictures[index].imageUrl,
                  width: ImageWidth.screen,
                ),
                fit: BoxFit.contain,
              ),
            ),
          ),
          SafeArea(
            bottom: false,
            child: AppHeader(
              style: AppHeaderStyle.onMedia,
              leading: AppCloseButton(
                onMedia: false,
                semanticLabel: context.l10n.modelViewerClose,
                onPressed: () => Navigator.of(context).pop(),
              ),
              center: Text(
                pictures[_page].title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.name.copyWith(color: colors.textPrimary),
              ),
              trailing: pictures.length > 1
                  ? Padding(
                      padding: const EdgeInsetsDirectional.only(
                        end: AppSpaceTokens.s8,
                      ),
                      child: Text(
                        '${_page + 1} / ${pictures.length}',
                        style: type.caption.copyWith(
                          color: colors.textSecondary,
                        ),
                      ),
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
  }
}
