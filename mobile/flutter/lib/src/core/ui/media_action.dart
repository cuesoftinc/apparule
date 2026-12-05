import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/action_row.dart' show LucideHeart;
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
  save(AppIcons.bookmark),
  menu(AppIcons.filter),
  close(AppIcons.close);

  const MediaActionKind(this.icon);

  final IconData icon;
}

/// The Figma `Media Action` Layout axis: Inline sits under a feed post
/// (primary ink), Rail stacks over media (on-media ink).
enum MediaActionLayout { inline, rail }

const String _bookmarkPath =
    'm19 21-7-4-7 4V5a2 2 0 0 1 2-2h10a2 2 0 0 1 2 2v16z';

/// MediaAction — the Figma `Media Action` set (465:5079): one control for
/// like, comment, repost, share, save, menu and close, in the Inline and
/// Rail layouts. [count] is the already formatted figure (`4.7k`). Active
/// fills the like heart and the save bookmark and turns repost violet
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
    final glyph = switch (kind) {
      MediaActionKind.like when active => LucideHeart(
        color: glyphColor,
        filled: true,
      ),
      MediaActionKind.like => LucideHeart(color: glyphColor),
      MediaActionKind.save => SvgPicture.string(
        _bookmark(glyphColor, active),
        width: 24,
        height: 24,
      ),
      _ => Icon(kind.icon, size: 24, color: glyphColor),
    };
    final label = count == null
        ? null
        : Text(
            count!,
            maxLines: 1,
            style: (rail ? context.appType.label : context.appType.countLarge)
                .copyWith(color: rail ? colors.textOnMedia : ink),
          );
    return AppTapArea(
      onPressed: onPressed,
      radius: BorderRadius.circular(context.appRadii.full),
      semanticLabel: semanticLabel,
      selected: active ? true : null,
      builder: (context, state) {
        if (rail) {
          return ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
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
                  glyph,
                  if (label != null) ...<Widget>[
                    const SizedBox(height: AppSpaceTokens.s2),
                    label,
                  ],
                ],
              ),
            ),
          );
        }
        return ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s10),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                glyph,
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

  static String _bookmark(Color color, bool filled) {
    final hex =
        '#${color.toARGB32().toRadixString(16).padLeft(8, '0').substring(2)}';
    return '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" '
        'fill="${filled ? hex : 'none'}" stroke="$hex" stroke-width="2" '
        'stroke-linecap="round" stroke-linejoin="round">'
        ' <path d="$_bookmarkPath"/></svg>';
  }
}
