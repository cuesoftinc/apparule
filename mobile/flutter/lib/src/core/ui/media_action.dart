import 'dart:async' show unawaited;

import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Media Action` Kind axis (465:5079).
enum MediaActionKind {
  like(AppIcons.heart),
  comment(AppIcons.comment),
  repost(AppIcons.repost),
  share(AppIcons.messages),
  save(AppIcons.tryOn),
  menu(AppIcons.filter),
  close(AppIcons.close);

  const MediaActionKind(this.icon);

  final IconData icon;
}

/// The Figma `Media Action` Layout axis: Inline sits under a feed post
/// (primary ink), Rail stacks over media (on-media ink).
enum MediaActionLayout { inline, rail }

const String _menuPath = 'M4 8H20M4 15H14';

/// The hanger is drawn 3 high in its 24 box (ink centre 9.4 against the
/// 12.4 of the Phosphor glyphs), so it is set 3 lower to share their centre.
const double _hangerDrop = 3;

const String _hangerPath =
    'M12 8V6.6C12.4549 6.6 12.8996 6.46511 13.2778 6.21238C13.656 5.95965 '
    '13.9508 5.60044 14.1249 5.18017C14.299 4.7599 14.3446 4.29745 14.2558 '
    '3.85129C14.1671 3.40514 13.948 2.99532 13.6263 2.67365C13.3047 2.35199 '
    '12.8949 2.13294 12.4487 2.04419C12.0026 1.95545 11.5401 2.001 11.1198 '
    '2.17508C10.6996 2.34916 10.3403 2.64396 10.0876 3.02219C9.83489 3.40042 '
    '9.7 3.8451 9.7 4.3M12 8L20.4 14.2C20.6248 14.3764 20.7903 14.6173 '
    '20.8742 14.8905C20.9581 15.1637 20.9563 15.456 20.8692 15.7282C20.7821 '
    '16.0003 20.6139 16.2393 20.387 16.413C20.1601 16.5868 19.8855 16.6869 '
    '19.6 16.7H4.4C4.11454 16.6869 3.83992 16.5868 3.61303 16.413C3.38615 '
    '16.2393 3.21785 16.0003 3.13076 15.7282C3.04367 15.456 3.04195 15.1637 '
    '3.12583 14.8905C3.20971 14.6173 3.37517 14.3764 3.6 14.2L12 8Z';

/// MediaAction — the Figma `Media Action` set (465:5079): one control for
/// like, comment, repost, share, save, menu and close, in the Inline and
/// Rail layouts. [count] is the already formatted figure (`4.7k`). Active
/// fills the like heart and the save hanger and turns repost violet
/// (SI-8). Not drawn on sponsored posts (the caller leaves it out).
class MediaAction extends StatelessWidget {
  const MediaAction({
    required this.kind,
    required this.onPressed,
    required this.semanticLabel,
    this.layout = MediaActionLayout.inline,
    this.active = false,
    this.count,
    super.key,
  });

  final MediaActionKind kind;
  final VoidCallback? onPressed;

  /// Accessible name; the figure is appended by the caller when it matters.
  final String semanticLabel;
  final MediaActionLayout layout;
  final bool active;
  final String? count;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final rail = layout == MediaActionLayout.rail;
    final ink = rail ? colors.textOnMedia : colors.textPrimary;
    final activeInk = kind == MediaActionKind.repost
        ? colors.violetSoft
        : colors.accentDefault;
    final glyphColor = active ? activeInk : ink;
    // Instagram draws every action glyph at 24 on both layouts.
    const art = AppIconTokens.md;
    final glyph = switch (kind) {
      MediaActionKind.like => Icon(
        active ? AppIcons.heartFilled : AppIcons.heart,
        size: art,
        color: glyphColor,
      ),
      MediaActionKind.save => SvgPicture.string(
        _glyph(_hangerPath, glyphColor, filled: active, drop: _hangerDrop),
        width: 24,
        height: 24,
      ),
      MediaActionKind.menu => SvgPicture.string(
        _glyph(_menuPath, glyphColor),
        width: 24,
        height: 24,
      ),
      MediaActionKind.comment ||
      MediaActionKind.share => Icon(kind.icon, size: art, color: glyphColor),
      _ => Icon(kind.icon, size: 24, color: glyphColor),
    };
    final shown = SizedBox.square(
      dimension: 24,
      child: Center(
        child: kind == MediaActionKind.like
            ? _LikePop(active: active, child: glyph)
            : glyph,
      ),
    );
    final label = count == null
        ? null
        : Text(
            count!,
            maxLines: 1,
            style: (rail ? context.appType.count : context.appType.countLarge)
                .copyWith(
                  color: rail ? colors.textOnMedia : ink,
                  shadows: rail
                      ? <Shadow>[
                          Shadow(
                            color: colors.overlayShadow,
                            offset: const Offset(0, 1),
                            blurRadius: 3,
                          ),
                        ]
                      : null,
                ),
          );
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.circular(context.appRadii.full),
      semanticLabel: semanticLabel,
      selected: active ? true : null,
      builder: (context, state) {
        if (rail) {
          return ConstrainedBox(
            constraints: const BoxConstraints(
              minWidth: AppLayoutTokens.touchTarget,
              minHeight: AppLayoutTokens.touchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpaceTokens.s10,
                AppSpaceTokens.s10,
                AppSpaceTokens.s10,
                AppSpaceTokens.s4,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  shown,
                  if (label != null) ...<Widget>[
                    const SizedBox(height: AppSpaceTokens.s2),
                    label,
                  ],
                ],
              ),
            ),
          );
        }
        // Inline glyphs: 8 each side of a 24 glyph, at least a 44 wide and
        // 48 high target.
        return ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: 44,
            minHeight: AppLayoutTokens.touchTarget,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                shown,
                if (label != null) ...<Widget>[
                  const SizedBox(width: AppSpaceTokens.s6),
                  label,
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  static String _glyph(
    String path,
    Color color, {
    bool filled = false,
    double drop = 0,
  }) {
    final hex =
        '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" '
        'fill="${filled ? hex : 'none'}" stroke="$hex" stroke-width="1.5" '
        'stroke-linecap="round" stroke-linejoin="round">'
        ' <g transform="translate(0 $drop)"><path d="$path"/></g></svg>';
  }
}

/// The like heart's pop: 1 to 0.8 to 1.15 to 1 over 240 ms as it fills.
/// Only a like plays it (an unlike is quiet); Reduce Motion skips it.
class _LikePop extends StatefulWidget {
  const _LikePop({required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<_LikePop> createState() => _LikePopState();
}

class _LikePopState extends State<_LikePop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );

  @override
  void didUpdateWidget(_LikePop old) {
    super.didUpdateWidget(old);
    if (!old.active && widget.active && !context.reduceMotion) {
      unawaited(_controller.forward(from: 0));
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final easing = context.appMotion.standardEasing;
    return ScaleTransition(
      scale: TweenSequence<double>(<TweenSequenceItem<double>>[
        TweenSequenceItem(
          tween: Tween<double>(
            begin: 1,
            end: 0.8,
          ).chain(CurveTween(curve: easing)),
          weight: 1,
        ),
        TweenSequenceItem(
          tween: Tween<double>(
            begin: 0.8,
            end: 1.15,
          ).chain(CurveTween(curve: easing)),
          weight: 1,
        ),
        TweenSequenceItem(
          tween: Tween<double>(
            begin: 1.15,
            end: 1,
          ).chain(CurveTween(curve: easing)),
          weight: 1,
        ),
      ]).animate(_controller),
      child: widget.child,
    );
  }
}
