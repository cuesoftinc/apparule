import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:material_ui/material_ui.dart';

/// AppActionRail — the Figma `Action Rail` (17:94): a vertical rail of 44 px
/// round icon buttons (Likes, Comments, Saves, Shares), each with its count
/// in on-media text. [liked] and [saved] draw the accent-tint On state. The
/// counts are copy: the caller formats them ("12.4k").
class AppActionRail extends StatelessWidget {
  const AppActionRail({
    required this.likes,
    required this.comments,
    required this.saves,
    required this.shares,
    required this.likeLabel,
    required this.commentLabel,
    required this.saveLabel,
    required this.shareLabel,
    this.liked = false,
    this.saved = false,
    this.onLike,
    this.onComment,
    this.onSave,
    this.onShare,
    super.key,
  });

  final String likes;
  final String comments;
  final String saves;
  final String shares;

  /// Accessible names of the four buttons.
  final String likeLabel;
  final String commentLabel;
  final String saveLabel;
  final String shareLabel;
  final bool liked;
  final bool saved;
  final VoidCallback? onLike;
  final VoidCallback? onComment;
  final VoidCallback? onSave;
  final VoidCallback? onShare;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        _RailItem(
          icon: AppIcons.heart,
          count: likes,
          label: likeLabel,
          selected: liked,
          onPressed: onLike,
        ),
        const SizedBox(height: AppSpaceTokens.s16),
        _RailItem(
          icon: AppIcons.comment,
          count: comments,
          label: commentLabel,
          onPressed: onComment,
        ),
        const SizedBox(height: AppSpaceTokens.s16),
        _RailItem(
          icon: AppIcons.bookmark,
          count: saves,
          label: saveLabel,
          selected: saved,
          onPressed: onSave,
        ),
        const SizedBox(height: AppSpaceTokens.s16),
        _RailItem(
          icon: AppIcons.share,
          count: shares,
          label: shareLabel,
          onPressed: onShare,
        ),
      ],
    );
  }
}

class _RailItem extends StatelessWidget {
  const _RailItem({
    required this.icon,
    required this.count,
    required this.label,
    required this.onPressed,
    this.selected = false,
  });

  final IconData icon;
  final String count;
  final String label;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        AppIconButton(
          icon: icon,
          size: AppIconButtonSize.l,
          selected: selected,
          onPressed: onPressed,
          semanticLabel: label,
        ),
        const SizedBox(height: AppSpaceTokens.s4),
        Text(
          count,
          style: typography.label.copyWith(color: colors.textOnMedia),
        ),
      ],
    );
  }
}
