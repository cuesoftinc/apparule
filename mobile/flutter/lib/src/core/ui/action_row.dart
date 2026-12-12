import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/ui/app_haptics.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/utils/formats.dart';
import 'package:material_ui/material_ui.dart';

/// ActionRow — the Figma `ActionRow` set (46:140); web sibling
/// `ActionRow.tsx`. Axes: `liked` f/t · `saved` f/t — the PostCard action
/// row (♥ 💬 ↗ ⌁save). MI-2: the like tap scales 1→0.8→1.15→1 (240ms
/// spring) and fills like-red; unlike has no animation (IG asymmetry).
/// MI-3: save dips −4px then fills. Icon-only controls carry semantics
/// labels (named-control canon); state changes announce via a live region.
class ActionRow extends StatefulWidget {
  const ActionRow({
    required this.liked,
    required this.saved,
    required this.likeCount,
    required this.onToggleLike,
    required this.onToggleSave,
    this.onComment,
    this.onShare,
    super.key,
  });

  final bool liked;
  final bool saved;

  /// Drives the polite live-region announcement (design.md §5).
  final int likeCount;

  final VoidCallback onToggleLike;
  final VoidCallback onToggleSave;
  final VoidCallback? onComment;
  final VoidCallback? onShare;

  @override
  State<ActionRow> createState() => _ActionRowState();
}

class _ActionRowState extends State<ActionRow> with TickerProviderStateMixin {
  late final AnimationController _likeBurst;
  late final Animation<double> _likeScale;
  late final AnimationController _saveDip;
  late final Animation<double> _saveOffset;

  @override
  void initState() {
    super.initState();
    _likeBurst = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 240),
    );
    _likeScale = TweenSequence<double>(<TweenSequenceItem<double>>[
      TweenSequenceItem(tween: Tween(begin: 1, end: 0.8), weight: 1),
      TweenSequenceItem(tween: Tween(begin: 0.8, end: 1.15), weight: 1),
      TweenSequenceItem(tween: Tween(begin: 1.15, end: 1), weight: 1),
    ]).animate(_likeBurst);
    _saveDip = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
    );
    _saveOffset = TweenSequence<double>(<TweenSequenceItem<double>>[
      TweenSequenceItem(tween: Tween(begin: 0, end: -4), weight: 1),
      TweenSequenceItem(tween: Tween(begin: -4, end: 0), weight: 1),
    ]).animate(_saveDip);
  }

  @override
  void dispose() {
    _likeBurst.dispose();
    _saveDip.dispose();
    super.dispose();
  }

  bool get _reducedMotion => MediaQuery.disableAnimationsOf(context);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;

    return Row(
      children: <Widget>[
        _ActionButton(
          semanticLabel: widget.liked
              ? context.l10n.reelsUnlike
              : context.l10n.reelsLike,
          toggled: widget.liked,
          onTap: () {
            if (!widget.liked) {
              // MI-2: animate on like only (IG asymmetry); MI-20 pairs
              // the light haptic with it (mobile Instagram-feel — the
              // live-QA "get to the level of the web" pass).
              if (!_reducedMotion) unawaited(_likeBurst.forward(from: 0));
              AppHaptics.light();
            }
            widget.onToggleLike();
          },
          child: ScaleTransition(
            scale: _likeScale,
            child: Icon(
              widget.liked ? AppIcons.heartFilled : AppIcons.heart,
              size: AppIconTokens.md,
              color: widget.liked ? colors.like : colors.text,
            ),
          ),
        ),
        _ActionButton(
          semanticLabel: context.l10n.commentsSheetTitle,
          onTap: widget.onComment,
          child: Icon(
            AppIcons.comment,
            size: AppIconTokens.md,
            color: colors.text,
          ),
        ),
        _ActionButton(
          semanticLabel: context.l10n.vaultShare,
          onTap: widget.onShare,
          child: Icon(
            AppIcons.messages,
            size: AppIconTokens.md,
            color: colors.text,
          ),
        ),
        // Live region mirrors the web sibling's aria-live like announcement.
        Semantics(
          liveRegion: true,
          label: widget.liked
              ? context.l10n.uiBLikedCount(formatCount(widget.likeCount))
              : context.l10n.uiBLikeCount(formatCount(widget.likeCount)),
          child: const SizedBox.shrink(),
        ),
        const Spacer(),
        _ActionButton(
          semanticLabel: widget.saved
              ? context.l10n.reelsUnsave
              : context.l10n.reelsSave,
          toggled: widget.saved,
          onTap: () {
            if (!_reducedMotion) unawaited(_saveDip.forward(from: 0));
            // MI-20: light haptic on save (set only — the un-action
            // stays quiet, the MI-2 asymmetry).
            if (!widget.saved) AppHaptics.light();
            widget.onToggleSave();
          },
          child: AnimatedBuilder(
            animation: _saveOffset,
            builder: (context, child) => Transform.translate(
              offset: Offset(0, _saveOffset.value),
              child: child,
            ),
            child: Icon(
              widget.saved ? AppIcons.bookmarkFilled : AppIcons.bookmark,
              size: AppIconTokens.md,
              color: colors.text,
            ),
          ),
        ),
      ],
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.semanticLabel,
    required this.child,
    required this.onTap,
    this.toggled,
  });

  final String semanticLabel;
  final Widget child;
  final VoidCallback? onTap;
  final bool? toggled;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semanticLabel,
      button: true,
      toggled: toggled,
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        // 44px minimum hit target (design.md §5).
        child: SizedBox(width: 44, height: 44, child: Center(child: child)),
      ),
    );
  }
}
