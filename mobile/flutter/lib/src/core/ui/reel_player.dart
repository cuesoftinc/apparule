import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/look_tag_chip.dart';
import 'package:apparule/src/core/ui/media_action.dart';
import 'package:apparule/src/core/ui/media_overlay.dart';
import 'package:apparule/src/core/ui/sound_toggle.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// ReelPlayer — the Figma `Reel Player` set (277:2242): one full-bleed
/// Reel. The [video] slot (the video surface, or the poster while it
/// loads) fills the frame under the scrims; the rail on the right carries
/// sound, like, comment, repost, share, try-on and more; the bottom left
/// has the look tag, the author with Follow, the caption (two lines then
/// more) and the audio line; a 2 px track along the bottom fills as it
/// plays. Tap toggles pause (the owner), double tap likes. [bottomInset]
/// keeps the stack clear of the tab bar (iOS glass pill, Android docked
/// bar). Counts arrive formatted. State Paused adds the centre play glyph.
class ReelPlayer extends StatelessWidget {
  const ReelPlayer({
    required this.video,
    required this.authorName,
    required this.authorImage,
    required this.caption,
    required this.audioLabel,
    this.following = false,
    this.lookLabel,
    this.likeCount,
    this.commentCount,
    this.repostCount,
    this.shareCount,
    this.tryOnCount,
    this.liked = false,
    this.reposted = false,
    this.muted = true,
    this.paused = false,
    this.progress = 0,
    this.bottomInset = 0,
    this.moreLabel = 'more',
    this.onTap,
    this.onDoubleTap,
    this.onAuthor,
    this.onFollow,
    this.onLook,
    this.onLike,
    this.onComment,
    this.onRepost,
    this.onShare,
    this.onTryOn,
    this.onMenu,
    this.onToggleSound,
    this.platform,
    super.key,
  });

  final Widget video;
  final String authorName;
  final ImageProvider<Object>? authorImage;
  final String caption;
  final String audioLabel;
  final bool following;
  final String? lookLabel;
  final String? likeCount;
  final String? commentCount;
  final String? repostCount;
  final String? shareCount;
  final String? tryOnCount;
  final bool liked;
  final bool reposted;
  final bool muted;
  final bool paused;

  /// 0 to 1 along the bottom track.
  final double progress;
  final double bottomInset;
  final String moreLabel;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final VoidCallback? onAuthor;
  final VoidCallback? onFollow;
  final VoidCallback? onLook;
  final VoidCallback? onLike;
  final VoidCallback? onComment;
  final VoidCallback? onRepost;
  final VoidCallback? onShare;
  final VoidCallback? onTryOn;
  final VoidCallback? onMenu;
  final VoidCallback? onToggleSound;
  final AppPlatform? platform;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final ios = AppPlatform.resolve(context, platform).isIos;
    return ColoredBox(
      color: colors.bgImmersive,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            onDoubleTap: onDoubleTap,
            child: video,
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
            height: 340,
            child: MediaOverlay(kind: MediaOverlayKind.fadeBottom),
          ),
          if (paused)
            Center(
              child: IgnorePointer(
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: colors.glassPill,
                    shape: BoxShape.circle,
                    border: Border.all(color: colors.glassRim),
                  ),
                  child: Icon(
                    AppIcons.play,
                    size: 28,
                    color: colors.textOnMedia,
                  ),
                ),
              ),
            ),
          Positioned(
            right: AppSpaceTokens.s4,
            bottom: bottomInset + AppSpaceTokens.s24,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                SoundToggle(muted: muted, onPressed: onToggleSound),
                MediaAction(
                  kind: MediaActionKind.like,
                  layout: MediaActionLayout.rail,
                  active: liked,
                  count: likeCount,
                  onPressed: onLike,
                  semanticLabel: liked ? 'Unlike' : 'Like',
                ),
                MediaAction(
                  kind: MediaActionKind.comment,
                  layout: MediaActionLayout.rail,
                  count: commentCount,
                  onPressed: onComment,
                  semanticLabel: 'Comment',
                ),
                MediaAction(
                  kind: MediaActionKind.repost,
                  layout: MediaActionLayout.rail,
                  active: reposted,
                  count: repostCount,
                  onPressed: onRepost,
                  semanticLabel: reposted ? 'Remove repost' : 'Repost',
                ),
                MediaAction(
                  kind: MediaActionKind.share,
                  layout: MediaActionLayout.rail,
                  count: shareCount,
                  onPressed: onShare,
                  semanticLabel: 'Share',
                ),
                AppTapArea(
                  onPressed: onTryOn,
                  radius: BorderRadius.circular(context.appRadii.full),
                  semanticLabel: 'Try on',
                  builder: (context, state) => ConstrainedBox(
                    constraints: const BoxConstraints(
                      minWidth: 44,
                      minHeight: 44,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(10, 10, 10, 4),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            AppIcons.tryOn,
                            size: 24,
                            color: colors.textOnMedia,
                          ),
                          if (tryOnCount != null)
                            Text(
                              tryOnCount!,
                              style: type.label.copyWith(
                                color: colors.textOnMedia,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
                MediaAction(
                  kind: MediaActionKind.menu,
                  layout: MediaActionLayout.rail,
                  onPressed: onMenu,
                  semanticLabel: 'More options',
                ),
              ],
            ),
          ),
          Positioned(
            left: AppSpaceTokens.s16,
            right: 64,
            bottom: bottomInset + AppSpaceTokens.s24,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (lookLabel != null)
                  LookTagChip(label: lookLabel!, onPressed: onLook),
                Row(
                  children: <Widget>[
                    StoryRing(
                      name: authorName,
                      image: authorImage,
                      size: StoryRingSize.s,
                      onPressed: onAuthor,
                    ),
                    Flexible(
                      child: Text(
                        authorName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: type.name.copyWith(color: colors.textOnMedia),
                      ),
                    ),
                    const SizedBox(width: AppSpaceTokens.s8),
                    if (!following)
                      LookTagChip(
                        label: 'Follow',
                        kind: LookTagKind.follow,
                        onPressed: onFollow,
                      ),
                  ],
                ),
                Text.rich(
                  TextSpan(
                    children: <InlineSpan>[
                      TextSpan(text: caption),
                      TextSpan(
                        text: ' $moreLabel',
                        style: type.body.copyWith(
                          color: colors.textOnMediaSoft,
                        ),
                      ),
                    ],
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: type.body.copyWith(color: colors.textOnMedia),
                ),
                const SizedBox(height: AppSpaceTokens.s6),
                Row(
                  children: <Widget>[
                    Icon(
                      AppIcons.music,
                      size: 14,
                      color: colors.textOnMediaSoft,
                    ),
                    const SizedBox(width: AppSpaceTokens.s6),
                    Flexible(
                      child: Text(
                        audioLabel,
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
          Positioned(
            left: AppSpaceTokens.s16,
            right: AppSpaceTokens.s16,
            bottom: bottomInset + (ios ? 12 : 8),
            child: Semantics(
              label: 'Playback position',
              value: '${(progress * 100).round()} percent',
              excludeSemantics: true,
              child: Container(
                height: 2,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: colors.overlayMediaTrack,
                  borderRadius: BorderRadius.circular(1),
                ),
                child: FractionallySizedBox(
                  alignment: Alignment.centerLeft,
                  widthFactor: progress.clamp(0, 1),
                  child: ColoredBox(color: colors.textOnMedia),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
