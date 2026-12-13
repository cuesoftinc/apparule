import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/follow_chip.dart';
import 'package:apparule/src/core/ui/morph_swap.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/skeleton_text.dart';
import 'package:apparule/src/core/ui/trailing_cap.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `UserRow` set's `trailing` axis — Follow (gradient) /
/// Following (quiet) / none (MI-7 morph; non-designers carry no button).
enum UserRowTrailing {
  /// Gradient "Follow" — the viewer doesn't follow this designer yet.
  follow,

  /// Quiet "Following" — tapping opens the MI-7 unfollow confirm.
  following,

  /// No trailing control (regular users can't be followed).
  none,
}

/// UserRow — the Figma `UserRow` set (§8.2b social rows); web sibling
/// `UserRow.tsx`. Avatar 32/44 + username + meta line + the MI-7
/// trailing morph. The row body is tappable ([onTap] opens the profile);
/// the trailing button routes to [onFollow] / [onFollowingTap] so
/// consumers arm the unfollow confirm instead of toggling blind.
/// Consumed by C12 followers/following and B2-parity search sections.
class UserRow extends StatelessWidget {
  const UserRow({
    required this.username,
    this.meta,
    this.image,
    this.verified = false,
    this.avatarSize = AvatarSize.s44,
    this.trailing = UserRowTrailing.none,
    this.onTap,
    this.onFollow,
    this.onFollowingTap,
    super.key,
  });

  final String username;

  /// Second line — display name, "· designer" suffix, bio segment.
  final String? meta;

  final ImageProvider<Object>? image;
  final bool verified;

  /// The Figma `avatar` axis: 32 (dense sheets) / 44 (default lists).
  final AvatarSize avatarSize;

  final UserRowTrailing trailing;

  /// Row-body tap — opens the profile.
  final VoidCallback? onTap;

  /// Gradient "Follow" tap (MI-7 morph, optimistic at the consumer).
  final VoidCallback? onFollow;

  /// Quiet "Following" tap — consumers open the unfollow confirm sheet
  /// (MI-7: unfollow is never a blind toggle).
  final VoidCallback? onFollowingTap;

  VoidCallback? get _trailingHandler => switch (trailing) {
    UserRowTrailing.follow => onFollow,
    UserRowTrailing.following => onFollowingTap,
    UserRowTrailing.none => null,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;

    Widget rowOf() => Row(
      children: <Widget>[
        Avatar(
          name: username,
          image: image,
          size: avatarSize,
          badge: verified ? AvatarBadge.designerVerified : AvatarBadge.none,
        ),
        const SizedBox(width: AppSpaceTokens.s12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                username,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: typography.bodyStrong.copyWith(
                  color: colors.textPrimary,
                ),
              ),
              if (meta case final meta?)
                Text(
                  meta,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: typography.caption.copyWith(
                    color: colors.textSecondary,
                  ),
                ),
            ],
          ),
        ),
        // Prop-contract (CLASS 3): the trailing morph renders only when
        // its handler exists — a Follow button that cannot follow is a
        // dead affordance.
        if (trailing != UserRowTrailing.none &&
            _trailingHandler != null) ...<Widget>[
          const SizedBox(width: AppSpaceTokens.s12),
          // MI-7: the state swap cross-morphs 150ms (D55), labels off
          // the l10n catalog like every consumer surface (D69).
          AppTrailingCap(
            child: MorphSwap(
              child: FollowChip(
                key: ValueKey<UserRowTrailing>(trailing),
                label: trailing == UserRowTrailing.follow
                    ? context.l10n.exploreFollow
                    : context.l10n.exploreFollowing,
                following: trailing == UserRowTrailing.following,
                onPressed: _trailingHandler,
              ),
            ),
          ),
        ],
      ],
    );

    const padding = EdgeInsets.symmetric(
      horizontal: AppLayoutTokens.pageMargin,
      vertical: AppSpaceTokens.s12,
    );
    if (onTap == null) {
      return Padding(padding: padding, child: rowOf());
    }
    return AppPressable(
      onPressed: onTap,
      builder: (context, state) => Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          Padding(padding: padding, child: rowOf()),
          ...appControlOverlays(
            context,
            state,
            radius: BorderRadius.circular(radii.md),
          ),
        ],
      ),
    );
  }
}

/// The loading drawing of a [UserRow]: the same 20 x 12 padding, the 44
/// avatar, the username line (Body Strong) over the meta line (Caption), and
/// an optional [trailing] slot for the loaded row's trailing control, so a
/// row keeps its height and every bone sits where the text lands.
class UserRowSkeleton extends StatelessWidget {
  const UserRowSkeleton({this.trailing, this.lineGap = 0, super.key});

  final Widget? trailing;

  /// The space between the two text lines (a row that spaces them).
  final double lineGap;

  @override
  Widget build(BuildContext context) {
    final type = Theme.of(context).extension<AppTypography>()!;
    return ExcludeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppLayoutTokens.pageMargin,
          vertical: AppSpaceTokens.s12,
        ),
        child: Row(
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            const Skeleton(kind: SkeletonKind.avatar),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: lineGap,
                children: <Widget>[
                  SkeletonTextLine(style: type.bodyStrong, width: 120),
                  SkeletonTextLine(style: type.caption, width: 80),
                ],
              ),
            ),
            ?trailing,
          ],
        ),
      ),
    );
  }
}
