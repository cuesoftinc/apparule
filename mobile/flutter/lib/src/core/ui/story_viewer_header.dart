import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/media_action.dart';
import 'package:apparule/src/core/ui/sponsored_chip.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// StoryViewerHeader — the Figma `Story Viewer Header` (490:7906): small
/// ring, name, age, a menu and a close, on media: an on-media [AppHeader] with
/// the ring leading, the name in the centre, menu and close trailing.
/// [sponsored] turns it into the story ad header (the Sponsored chip
/// replaces the age).
class StoryViewerHeader extends StatelessWidget {
  const StoryViewerHeader({
    required this.name,
    required this.image,
    required this.age,
    required this.onMenu,
    required this.onClose,
    this.sponsored = false,
    this.onSponsored,
    this.onAuthor,
    this.menuLabel,
    this.closeLabel,
    this.platform,
    super.key,
  });

  final String name;
  final ImageProvider<Object>? image;
  final String age;
  final VoidCallback? onMenu;
  final VoidCallback onClose;
  final bool sponsored;
  final VoidCallback? onSponsored;

  /// Opens the author's profile from the ring and the name.
  final VoidCallback? onAuthor;
  final String? menuLabel;
  final String? closeLabel;
  final AppPlatform? platform;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    return AppHeader(
      style: AppHeaderStyle.onMedia,
      platform: platform,
      leading: StoryRing(
        name: name,
        image: image,
        size: StoryRingSize.s,
        onPressed: onAuthor,
      ),
      center: AppTapArea(
        onPressed: onAuthor,
        radius: BorderRadius.circular(context.appRadii.sm),
        semanticLabel: name,
        dim: false,
        builder: (context, state) => Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: type.name.copyWith(color: colors.textOnMedia),
            ),
            if (!sponsored)
              Text(
                age,
                maxLines: 1,
                style: type.caption.copyWith(color: colors.textOnMediaSoft),
              ),
          ],
        ),
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (sponsored) Flexible(child: SponsoredChip(onPressed: onSponsored)),
          if (onMenu != null)
            MediaAction(
              kind: MediaActionKind.menu,
              layout: MediaActionLayout.rail,
              onPressed: onMenu,
              semanticLabel: menuLabel ?? context.l10n.storyMenuLabel,
            ),
          AppCloseButton(
            onPressed: onClose,
            platform: platform,
            semanticLabel: closeLabel ?? context.l10n.storyCloseLabel,
          ),
        ],
      ),
    );
  }
}
