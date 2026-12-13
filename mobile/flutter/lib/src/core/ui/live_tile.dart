import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/focus_photo.dart';
import 'package:apparule/src/core/ui/live_badge.dart';
import 'package:apparule/src/core/ui/media_overlay.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart'
    show portraitCardAspect;
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/viewer_count_chip.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Live Tile` Kind axis (282:1715).
enum LiveTileKind { live, upcoming, replay }

/// LiveTile — the Figma `Live Tile` set (282:1715): a 170 wide tile, 3:4
/// portrait at every width ([portraitCardAspect], R34), for
/// the Runways row and Discover. Live shows the red badge and the viewer
/// count, Upcoming the date chip, Replay the Replay badge and the count.
/// The host chip (a 32 px avatar, the host name over the title) sits 10 px
/// from the bottom-left over a bottom scrim. [meta] is the viewer count or
/// the start time, formatted by the caller from the sample clock.
class LiveTile extends StatelessWidget {
  const LiveTile({
    required this.kind,
    required this.title,
    required this.host,
    required this.hostImage,
    required this.image,
    required this.meta,
    required this.onPressed,
    this.width = phoneWidth,
    this.focus = false,
    super.key,
  });

  final LiveTileKind kind;
  final String title;
  final String host;
  final ImageProvider<Object>? hostImage;
  final ImageProvider<Object>? image;
  final String meta;
  final VoidCallback? onPressed;

  /// 170 in the component; the Runways rows stretch the tiles across. The
  /// height always follows: [heightFor].
  final double width;

  /// The component's width.
  static const double phoneWidth = 170;

  /// The height of a tile [width] wide: the one 3:4 portrait shape.
  static double heightFor(double width) => width / portraitCardAspect;

  /// Keeps the person's head in frame (the iPad tiles); the phone tile
  /// centres its picture.
  final bool focus;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final radius = BorderRadius.circular(context.appRadii.lg);
    return AppTapArea(
      onPressed: onPressed,
      radius: radius,
      semanticLabel: '$title, $host, $meta',
      builder: (context, state) => SizedBox(
        width: width,
        height: heightFor(width),
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              if (focus) FocusPhoto(image: image) else AppPhoto(image: image),
              const Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 120,
                child: MediaOverlay(kind: MediaOverlayKind.fadeBottom),
              ),
              PositionedDirectional(
                start: AppSpaceTokens.s8,
                top: AppSpaceTokens.s8,
                child: switch (kind) {
                  LiveTileKind.live => const LiveBadge(),
                  LiveTileKind.replay => const LiveBadge(
                    kind: LiveBadgeKind.replay,
                  ),
                  LiveTileKind.upcoming => Container(
                    height: AppSpaceTokens.s24,
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpaceTokens.s8,
                    ),
                    decoration: BoxDecoration(
                      color: colors.overlayScrim,
                      borderRadius: BorderRadius.circular(
                        context.appRadii.full,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          AppIcons.calendar,
                          size: AppSpaceTokens.s12,
                          color: colors.textOnMedia,
                        ),
                        const SizedBox(width: AppSpaceTokens.s4),
                        Text(
                          meta,
                          maxLines: 1,
                          style: type.label.copyWith(color: colors.textOnMedia),
                        ),
                      ],
                    ),
                  ),
                },
              ),
              if (kind != LiveTileKind.upcoming)
                PositionedDirectional(
                  end: AppSpaceTokens.s8,
                  top: AppSpaceTokens.s8,
                  child: ViewerCountChip(count: meta),
                ),
              PositionedDirectional(
                start: AppSpaceTokens.s10,
                bottom: AppSpaceTokens.s10,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Avatar(
                      name: host.trim().isEmpty ? title : host,
                      size: AvatarSize.s32,
                      image: hostImage,
                      hairline: true,
                    ),
                    const SizedBox(width: AppSpaceTokens.s8),
                    SizedBox(
                      width: width - 58,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          if (host.trim().isNotEmpty)
                            Text(
                              host,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: type.label.copyWith(
                                color: colors.textOnMedia,
                              ),
                            ),
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: type.caption.copyWith(
                              color: colors.textOnMedia,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// LiveTileSkeleton — a [LiveTile] [width] wide before it loads: the same
/// width, height, shape and corners.
class LiveTileSkeleton extends StatelessWidget {
  const LiveTileSkeleton({this.width = LiveTile.phoneWidth, super.key});

  final double width;

  @override
  Widget build(BuildContext context) => Skeleton.block(
    width: width,
    height: LiveTile.heightFor(width),
    radius: context.appRadii.lg,
  );
}
