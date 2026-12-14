import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/radius_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/author_name_tap.dart';
import 'package:apparule/src/core/ui/look_tag_chip.dart';
import 'package:apparule/src/core/ui/media_action.dart';
import 'package:apparule/src/core/ui/sound_toggle.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/core/ui/try_on_pill.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/user_text.dart';
import 'package:material_ui/material_ui.dart';

/// ReelPlayer — the Figma `Reel Player` set (277:2242): one full-bleed
/// Reel. The [video] slot (the video surface, or the poster while it
/// loads) fills the frame under the scrims; the rail on the right carries
/// sound, like, comment, repost, share, save and the menu; the bottom left
/// has the look tag, the author with Follow, the caption (two lines then
/// more) and the audio line; a 2 px track along the bottom fills as it
/// plays. Tap toggles sound, double tap likes, holding pauses. The stack
/// ends 112 dp above the bottom (clear of the floating tab bar on both
/// platforms), the video running under the bar.
/// Counts arrive formatted.
/// State Paused adds the centre play glyph.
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
    this.saveCount,
    this.liked = false,
    this.reposted = false,
    this.saved = false,
    this.muted = true,
    this.paused = false,
    this.progress = 0,
    this.smoothProgress = false,
    this.moreLabel,
    this.followLabel,
    this.soundOffLabel,
    this.soundOnLabel,
    this.onTap,
    this.onDoubleTap,
    this.onHold,
    this.onAuthor,
    this.onFollow,
    this.onLook,
    this.onTryOn,
    this.tryOnLabel,
    this.onLike,
    this.onComment,
    this.onRepost,
    this.onShare,
    this.onSave,
    this.onMenu,
    this.onToggleSound,
    this.platform,
    this.card = false,
    super.key,
  });

  /// The player is a rounded card beside a rail (medium and expanded
  /// windows): no bar sits under it, so its controls ride low.
  final bool card;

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
  final String? saveCount;
  final bool liked;
  final bool reposted;
  final bool saved;
  final bool muted;
  final bool paused;

  /// 0 to 1 along the bottom track.
  final double progress;

  /// The progress arrives in steps (video_player reports the position every
  /// 100 ms): glide across each step, no longer, so the bar never runs
  /// behind the clip or on past a stall.
  final bool smoothProgress;
  final String? moreLabel;
  final String? followLabel;
  final String? soundOffLabel;
  final String? soundOnLabel;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;

  /// Pressing and holding pauses; letting go plays on.
  final ValueChanged<bool>? onHold;
  final VoidCallback? onAuthor;
  final VoidCallback? onFollow;
  final VoidCallback? onLook;

  /// The Try On pill beside the look tag; null (the post's 3D garment is not
  /// ready) draws none.
  final VoidCallback? onTryOn;
  final String? tryOnLabel;
  final VoidCallback? onLike;
  final VoidCallback? onComment;
  final VoidCallback? onRepost;

  /// Share, with the Share button's own context so the iPad popover points
  /// at it.
  final ValueChanged<BuildContext>? onShare;
  final VoidCallback? onSave;

  /// The ⋯ on the rail; null draws no ⋯, since a menu with nothing in it
  /// would be a button that does nothing.
  final VoidCallback? onMenu;
  final VoidCallback? onToggleSound;
  final AppPlatform? platform;

  /// The stack's bottom edge, from the player's bottom (Figma 740 of 852).
  static const double stackBottom = 112;

  /// The stack's bottom edge in the card of a window with a rail.
  static const double cardStackBottom = 20;

  /// The progress track's bottom edge (Figma top 748, 2 high).
  static const double trackBottom = 102;

  /// The progress track's bottom edge in the card.
  static const double cardTrackBottom = 8;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final moreLabel = this.moreLabel ?? l10n.homeCaptionMore;
    final followLabel = this.followLabel ?? l10n.reelsFollow;
    final soundOffLabel = this.soundOffLabel ?? l10n.reelsSoundOff;
    final soundOnLabel = this.soundOnLabel ?? l10n.reelsSoundOn;
    final tryOnLabel = this.tryOnLabel ?? l10n.tryOnPill;
    final colors = context.appColors;
    final type = context.appType;
    final bottom = card ? cardStackBottom : stackBottom;
    final shadow = <Shadow>[
      Shadow(
        color: colors.overlayShadow,
        offset: const Offset(0, 1),
        blurRadius: 3,
      ),
    ];
    TextStyle on(TextStyle style, {Color? color}) =>
        style.copyWith(color: color ?? colors.textOnMedia, shadows: shadow);
    return ColoredBox(
      color: colors.bgImmersive,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onTap,
            onDoubleTap: onDoubleTap,
            onLongPressStart: (_) => onHold?.call(true),
            onLongPressEnd: (_) => onHold?.call(false),
            onLongPressCancel: () => onHold?.call(false),
            child: video,
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 0,
            height: 160,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const <double>[0, 0.5, 1],
                    colors: <Color>[
                      colors.overlayScrim,
                      colors.overlayScrim,
                      colors.overlayScrimClear,
                    ],
                  ),
                ),
              ),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            top: 292,
            bottom: 0,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    stops: const <double>[0, 0.35, 1],
                    colors: <Color>[
                      colors.overlayScrimClear,
                      colors.overlayScrimMid,
                      colors.overlayScrim,
                    ],
                  ),
                ),
              ),
            ),
          ),
          PositionedDirectional(
            end: 0,
            top: 260,
            bottom: 0,
            width: 190,
            child: IgnorePointer(
              child: Opacity(
                opacity: 0.65,
                child: CustomPaint(
                  painter: _RailFadePainter(colors.overlayScrim),
                ),
              ),
            ),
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
                    size: AppIconTokens.lg,
                    color: colors.textOnMedia,
                  ),
                ),
              ),
            ),
          PositionedDirectional(
            end: AppSpaceTokens.s8,
            bottom: bottom,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpaceTokens.s4),
                  child: SoundToggle(
                    muted: muted,
                    onPressed: onToggleSound,
                    mutedLabel: soundOffLabel,
                    unmutedLabel: soundOnLabel,
                  ),
                ),
                MediaAction(
                  kind: MediaActionKind.like,
                  layout: MediaActionLayout.rail,
                  active: liked,
                  count: likeCount,
                  onPressed: onLike,
                  semanticLabel: liked ? l10n.reelsUnlike : l10n.reelsLike,
                ),
                MediaAction(
                  kind: MediaActionKind.comment,
                  layout: MediaActionLayout.rail,
                  count: commentCount,
                  onPressed: onComment,
                  semanticLabel: context.l10n.reelsComment,
                ),
                MediaAction(
                  kind: MediaActionKind.repost,
                  layout: MediaActionLayout.rail,
                  active: reposted,
                  count: repostCount,
                  onPressed: onRepost,
                  semanticLabel: reposted
                      ? l10n.reelsRemoveRepost
                      : l10n.reelsRepost,
                ),
                Builder(
                  builder: (button) => MediaAction(
                    kind: MediaActionKind.share,
                    layout: MediaActionLayout.rail,
                    count: shareCount,
                    onPressed: onShare == null ? null : () => onShare!(button),
                    semanticLabel: context.l10n.vaultShare,
                  ),
                ),
                MediaAction(
                  kind: MediaActionKind.save,
                  layout: MediaActionLayout.rail,
                  active: saved,
                  count: saveCount,
                  onPressed: onSave,
                  semanticLabel: saved ? l10n.reelsUnsave : l10n.reelsSave,
                ),
                if (onMenu != null)
                  MediaAction(
                    kind: MediaActionKind.menu,
                    layout: MediaActionLayout.rail,
                    onPressed: onMenu,
                    semanticLabel: context.l10n.postOptionsLabel,
                  ),
              ],
            ),
          ),
          PositionedDirectional(
            start: 0,
            end: 64,
            bottom: bottom,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: AppSpaceTokens.s8,
              children: <Widget>[
                if (lookLabel != null || onTryOn != null)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: AppLayoutTokens.pageMargin,
                    ),
                    child: Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: AppSpaceTokens.s12,
                      runSpacing: AppSpaceTokens.s8,
                      children: <Widget>[
                        if (lookLabel != null)
                          LookTagChip(label: lookLabel!, onPressed: onLook),
                        if (onTryOn != null)
                          TryOnPill(label: tryOnLabel, onPressed: onTryOn),
                      ],
                    ),
                  ),
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: AppSpaceTokens.s14,
                  ),
                  child: Row(
                    children: <Widget>[
                      StoryRing(
                        name: authorName,
                        image: authorImage,
                        kind: StoryRingKind.none,
                        size: StoryRingSize.s,
                        onPressed: onAuthor,
                      ),
                      const SizedBox(width: AppSpaceTokens.s12),
                      Flexible(
                        child: AuthorNameTap(
                          onPressed: onAuthor,
                          child: Text(
                            authorName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: on(type.name),
                          ),
                        ),
                      ),
                      if (!following) ...<Widget>[
                        const SizedBox(width: AppSpaceTokens.s12),
                        LookTagChip(
                          label: followLabel,
                          kind: LookTagKind.follow,
                          onPressed: onFollow,
                        ),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppLayoutTokens.pageMargin,
                  ),
                  child: _ReelCaption(
                    text: caption,
                    moreLabel: moreLabel,
                    style: on(type.body),
                  ),
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.only(
                    start: AppLayoutTokens.pageMargin,
                  ),
                  child: Row(
                    children: <Widget>[
                      Icon(
                        AppIcons.note,
                        size: AppIconTokens.tiny,
                        color: colors.textOnMediaSoft,
                      ),
                      const SizedBox(width: AppSpaceTokens.s8),
                      Flexible(
                        child: Text(
                          audioLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: on(
                            type.caption,
                            color: colors.textOnMediaSoft,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: AppLayoutTokens.pageMargin,
            right: AppLayoutTokens.pageMargin,
            bottom: card ? cardTrackBottom : trackBottom,
            child: Semantics(
              label: context.l10n.reelsPlaybackPosition,
              value: context.l10n.uiBPercentValue((progress * 100).round()),
              excludeSemantics: true,
              child: Container(
                height: 2,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: colors.overlayMediaTrack,
                  borderRadius: BorderRadius.circular(AppRadiusTokens.full),
                ),
                child: _Track(
                  progress: progress.clamp(0, 1),
                  smooth: smoothProgress,
                  color: colors.textOnMedia,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The filled part of the track; glides between reported steps when
/// [smooth], and jumps back at once when the clip loops.
class _Track extends StatefulWidget {
  const _Track({
    required this.progress,
    required this.smooth,
    required this.color,
  });

  final double progress;
  final bool smooth;
  final Color color;

  @override
  State<_Track> createState() => _TrackState();
}

class _TrackState extends State<_Track> {
  /// video_player's position tick.
  static const Duration _step = Duration(milliseconds: 100);

  double _last = 0;

  @override
  Widget build(BuildContext context) {
    final glide =
        widget.smooth &&
        widget.progress >= _last &&
        !MediaQuery.disableAnimationsOf(context);
    _last = widget.progress;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: widget.progress),
      duration: glide ? _step : Duration.zero,
      builder: (context, value, _) => FractionallySizedBox(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: value,
        child: ColoredBox(color: widget.color),
      ),
    );
  }
}

/// The Figma `Overlay` Fade Edge behind the rail: an ellipse centred on the
/// right edge, solid to 60 percent of its radius, then clear.
class _RailFadePainter extends CustomPainter {
  const _RailFadePainter(this.scrim);

  final Color scrim;

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..save()
      ..translate(size.width, size.height / 2)
      ..scale(size.width, size.height / 2);
    final shader = RadialGradient(
      stops: const <double>[0, 0.6, 1],
      colors: <Color>[scrim, scrim, scrim.withValues(alpha: 0)],
    ).createShader(Rect.fromCircle(center: Offset.zero, radius: 1));
    canvas
      ..drawRect(const Rect.fromLTRB(-1, -1, 1, 1), Paint()..shader = shader)
      ..restore();
  }

  @override
  bool shouldRepaint(_RailFadePainter old) => old.scrim != scrim;
}

/// The caption: two lines ending in "… more"; a tap opens the whole text
/// and a tap again folds it.
class _ReelCaption extends StatefulWidget {
  const _ReelCaption({
    required this.text,
    required this.moreLabel,
    required this.style,
  });

  final String text;
  final String moreLabel;
  final TextStyle style;

  @override
  State<_ReelCaption> createState() => _ReelCaptionState();
}

class _ReelCaptionState extends State<_ReelCaption> {
  bool _open = false;
  String? _clipKey;
  String? _clipHead;

  @override
  void didUpdateWidget(_ReelCaption old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) _open = false;
  }

  /// The longest head of the caption that still fits two lines with
  /// "… more" after it; null when the whole caption fits.
  String? _clip(double width, TextScaler scaler) {
    final key = '${widget.text}|$width|${scaler.scale(14)}|${widget.moreLabel}';
    if (key == _clipKey) return _clipHead;
    _clipKey = key;
    return _clipHead = _measure(width, scaler);
  }

  String? _measure(double width, TextScaler scaler) {
    bool fits(String value) {
      final painter = TextPainter(
        text: TextSpan(text: value, style: widget.style),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 2,
      )..layout(maxWidth: width);
      final ok = !painter.didExceedMaxLines;
      painter.dispose();
      return ok;
    }

    if (fits(widget.text)) return null;
    var low = 0;
    var high = widget.text.length;
    while (low < high) {
      final mid = (low + high + 1) ~/ 2;
      final head = widget.text.substring(0, mid).trimRight();
      if (fits('$head… ${widget.moreLabel}')) {
        low = mid;
      } else {
        high = mid - 1;
      }
    }
    return widget.text.substring(0, low).trimRight();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth < 300 ? constraints.maxWidth : 300.0;
        final head = _clip(width, MediaQuery.textScalerOf(context));
        final folded = head != null && !_open;
        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: head == null ? null : () => setState(() => _open = !_open),
          child: SizedBox(
            width: width,
            child: UserText(
              folded ? '$head… ${widget.moreLabel}' : widget.text,
              style: widget.style,
            ),
          ),
        );
      },
    );
  }
}
