import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Reel Grid Tile` Kind axis (277:1143).
enum ReelGridKind { reel, post }

/// ReelGridTile — the Figma `Reel Grid Tile` set (277:1143): a 4:5 tile in
/// the profile and Discover grids. A Reel shows its view count with a play
/// glyph, a Post its photo; [reposted] adds the small repost glyph on the
/// Reposts tab. [views] arrives formatted.
class ReelGridTile extends StatelessWidget {
  const ReelGridTile({
    required this.image,
    required this.semanticLabel,
    required this.onPressed,
    this.kind = ReelGridKind.reel,
    this.views,
    this.reposted = false,
    this.fill = false,
    super.key,
  });

  final ImageProvider<Object>? image;
  final String semanticLabel;
  final VoidCallback? onPressed;
  final ReelGridKind kind;
  final String? views;
  final bool reposted;

  /// The tile takes the whole grid cell instead of its own 4:5 shape (the
  /// iPad grids size the cell from the frames).
  final bool fill;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.zero,
      semanticLabel: semanticLabel,
      builder: (context, state) {
        final stack = Stack(
          fit: StackFit.expand,
          children: <Widget>[
            AppPhoto(image: image),
            if (kind == ReelGridKind.reel && views != null)
              Positioned(
                left: AppSpaceTokens.s6,
                bottom: AppSpaceTokens.s6,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Icon(AppIcons.play, size: 14, color: colors.textOnMedia),
                    const SizedBox(width: 2),
                    Text(
                      views!,
                      style: context.appType.count.copyWith(
                        color: colors.textOnMedia,
                      ),
                    ),
                  ],
                ),
              ),
            if (reposted)
              Positioned(
                top: AppSpaceTokens.s6,
                right: AppSpaceTokens.s6,
                child: Icon(
                  AppIcons.repost,
                  size: 16,
                  color: colors.textOnMedia,
                ),
              ),
          ],
        );
        return fill
            ? SizedBox.expand(child: stack)
            : AspectRatio(aspectRatio: 118 / 148, child: stack);
      },
    );
  }
}
