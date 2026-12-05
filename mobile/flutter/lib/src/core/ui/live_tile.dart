import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/live_badge.dart';
import 'package:apparule/src/core/ui/media_overlay.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/viewer_count_chip.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Live Tile` Kind axis (282:1715).
enum LiveTileKind { live, upcoming, replay }

/// LiveTile — the Figma `Live Tile` set (282:1715): a 170 x 260 tile for
/// the Runways row and Discover. Live shows the red badge and the viewer
/// count, Upcoming the start time pill, Replay the Replay badge. The host
/// and the title sit over a bottom scrim. [meta] is the viewer count or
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
    super.key,
  });

  final LiveTileKind kind;
  final String title;
  final String host;
  final ImageProvider<Object>? hostImage;
  final ImageProvider<Object>? image;
  final String meta;
  final VoidCallback? onPressed;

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
        width: 170,
        height: 260,
        child: ClipRRect(
          borderRadius: radius,
          child: Stack(
            fit: StackFit.expand,
            children: <Widget>[
              AppPhoto(image: image),
              const Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                height: 140,
                child: MediaOverlay(kind: MediaOverlayKind.fadeBottom),
              ),
              Positioned(
                left: AppSpaceTokens.s8,
                top: AppSpaceTokens.s8,
                child: switch (kind) {
                  LiveTileKind.live => const LiveBadge(),
                  LiveTileKind.replay => const LiveBadge(
                    kind: LiveBadgeKind.replay,
                  ),
                  LiveTileKind.upcoming => Container(
                    height: 24,
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.glassPill,
                      borderRadius: BorderRadius.circular(
                        context.appRadii.full,
                      ),
                      border: Border.all(color: colors.glassRim),
                    ),
                    child: Text(
                      meta,
                      style: type.label.copyWith(color: colors.textOnMedia),
                    ),
                  ),
                },
              ),
              if (kind != LiveTileKind.upcoming)
                Positioned(
                  right: AppSpaceTokens.s8,
                  top: AppSpaceTokens.s8,
                  child: ViewerCountChip(count: meta),
                ),
              Positioned(
                left: AppSpaceTokens.s8,
                right: AppSpaceTokens.s8,
                bottom: AppSpaceTokens.s8,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    Text(
                      title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: type.bodyStrong.copyWith(
                        color: colors.textOnMedia,
                      ),
                    ),
                    const SizedBox(height: AppSpaceTokens.s4),
                    Row(
                      children: <Widget>[
                        Avatar(
                          name: host,
                          size: AvatarSize.xs,
                          image: hostImage,
                        ),
                        const SizedBox(width: AppSpaceTokens.s6),
                        Expanded(
                          child: Text(
                            host,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: type.caption.copyWith(
                              color: colors.textOnMediaSoft,
                            ),
                          ),
                        ),
                      ],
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
