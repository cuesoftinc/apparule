import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/language_tokens.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/morph_swap.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/user_text.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Profile Header` Kind axis (528:4038).
enum ProfileHeaderKind { own, designer }

/// How the header lays itself out for the room it has: [phone] stacks the
/// avatar and stats over the text on the page margin; [inline] is the tablet
/// header, the avatar beside the stats, name, bio and buttons of their
/// designed width.
enum ProfileHeaderLayout { phone, inline }

/// One stat in the header: a figure and its label.
@immutable
class ProfileStat {
  const ProfileStat({
    required this.figure,
    required this.label,
    this.onPressed,
  });

  final String figure;
  final String label;
  final VoidCallback? onPressed;
}

/// ProfileHeader — the Figma `Profile Header` set (528:4038), as Instagram's:
/// the 86 px Story Ring avatar, three stats (Looks, Followers, Following) in
/// semibold 16 over 13 beside it, name, a bio of up to three lines, a meta
/// line (city, Made to Measure, lead time) and two equal grey 40 px buttons,
/// all on the 20 page margin. Own: Edit Profile and Share
/// Profile, the avatar with the add badge. Designer: Follow (or Following)
/// and Message, the avatar ringed when a story is live. A null
/// [primaryLabel] draws the second button alone (a shopper has nothing to
/// follow). Platform changes the button radius (iOS 12, Android pill). The
/// [layout] is the phone stack unless the window has room.
class ProfileHeader extends StatelessWidget {
  const ProfileHeader({
    required this.kind,
    required this.name,
    required this.image,
    required this.stats,
    required this.secondaryLabel,
    required this.onSecondary,
    this.primaryLabel,
    this.onPrimary,
    this.bio,
    this.meta,
    this.metaIcon = AppIcons.link,
    this.hasStory = false,
    this.following = false,
    this.loading = false,
    this.onAvatar,
    this.addStory = true,
    this.nameMarks,
    this.layout = ProfileHeaderLayout.phone,
    this.platform,
    super.key,
  });

  /// The header's layout for the room it has.
  final ProfileHeaderLayout layout;

  final ProfileHeaderKind kind;
  final String name;

  /// The verified press or buyer marks that sit by the name.
  final Widget? nameMarks;
  final ImageProvider<Object>? image;
  final List<ProfileStat> stats;
  final String? bio;
  final String? meta;
  final IconData metaIcon;
  final bool hasStory;

  /// Designer: the viewer follows this designer, so the primary button is
  /// the quiet "Following".
  final bool following;

  /// The grid below is still loading: the primary action draws as the quiet,
  /// disabled button until it lands (Figma `Profile · Loading`).
  final bool loading;
  final String? primaryLabel;
  final VoidCallback? onPrimary;
  final String secondaryLabel;
  final VoidCallback? onSecondary;
  final VoidCallback? onAvatar;

  /// Own profile: the avatar carries the add-story plus; false where no
  /// story can be made (the deployment takes no photos), and the avatar is
  /// the bare photo, opening the own story if one is up ([onAvatar]).
  final bool addStory;
  final AppPlatform? platform;

  /// The width of an inline header's button.
  static const double inlineButtonWidth = 160;

  /// The least height of a stat's tap area.
  static const double statHeight = 44;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final designer = kind == ProfileHeaderKind.designer;
    final inline = layout == ProfileHeaderLayout.inline;
    final ring = StoryRing(
      name: name,
      image: image,
      size: StoryRingSize.xl,
      kind: designer
          ? (hasStory ? StoryRingKind.unseen : StoryRingKind.none)
          : StoryRingKind.ownAdd,
      addBadge: designer || addStory,
      onPressed: onAvatar,
    );
    final statsRow = Row(
      mainAxisSize: inline ? MainAxisSize.min : MainAxisSize.max,
      spacing: inline ? AppSpaceTokens.s24 : 0,
      children: <Widget>[
        for (final stat in stats) _stat(context, stat, colors, type, inline),
      ],
    );
    final nameText = nameMarks == null
        ? UserText(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: type.name.copyWith(color: colors.textPrimary),
          )
        : Row(
            children: <Widget>[
              Flexible(
                child: UserText(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.name.copyWith(color: colors.textPrimary),
                ),
              ),
              const SizedBox(width: AppSpaceTokens.s6),
              nameMarks!,
            ],
          );
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        nameText,
        if (bio != null) ...<Widget>[
          const SizedBox(height: AppSpaceTokens.s4),
          UserText(
            bio!,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: type.body.copyWith(color: colors.textPrimary),
          ),
        ],
        if (meta != null) ...<Widget>[
          const SizedBox(height: AppSpaceTokens.s4),
          Row(
            children: <Widget>[
              Icon(
                metaIcon,
                size: AppIconTokens.small,
                color: colors.textSecondary,
              ),
              const SizedBox(width: AppSpaceTokens.s6),
              Expanded(
                child: Text(
                  meta!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: type.caption.copyWith(color: colors.textSecondary),
                ),
              ),
            ],
          ),
        ],
      ],
    );
    Widget button(Widget child) => inline
        ? SizedBox(width: inlineButtonWidth, child: child)
        : Expanded(child: child);
    final buttons = Row(
      mainAxisSize: inline ? MainAxisSize.min : MainAxisSize.max,
      children: <Widget>[
        if (primaryLabel != null) ...<Widget>[
          button(
            MorphSwap(
              child: Button(
                key: ValueKey<bool>(following),
                label: primaryLabel!,
                onPressed: loading ? null : onPrimary,
                kind: designer && !following && !loading
                    ? ButtonKind.primary
                    : ButtonKind.tonal,
                size: ButtonSize.sm,
                expand: true,
                platform: platform,
              ),
            ),
          ),
          const SizedBox(width: AppLayoutTokens.itemGap),
        ],
        button(
          Button(
            label: secondaryLabel,
            onPressed: onSecondary,
            kind: ButtonKind.tonal,
            size: ButtonSize.sm,
            expand: true,
            platform: platform,
          ),
        ),
      ],
    );
    const padding = EdgeInsets.fromLTRB(
      AppLayoutTokens.pageMargin,
      AppSpaceTokens.s12,
      AppLayoutTokens.pageMargin,
      AppLayoutTokens.itemGap,
    );
    if (inline) {
      return Padding(
        padding: padding,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            ring,
            const SizedBox(width: AppSpaceTokens.s24),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  statsRow,
                  const SizedBox(height: AppLayoutTokens.itemGap),
                  text,
                  const SizedBox(height: AppLayoutTokens.blockGap),
                  buttons,
                ],
              ),
            ),
          ],
        ),
      );
    }
    return Padding(
      padding: padding,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              ring,
              const SizedBox(width: AppSpaceTokens.s20),
              Expanded(child: statsRow),
            ],
          ),
          const SizedBox(height: AppLayoutTokens.itemGap),
          text,
          const SizedBox(height: AppLayoutTokens.blockGap),
          buttons,
        ],
      ),
    );
  }

  Widget _stat(
    BuildContext context,
    ProfileStat stat,
    AppColors colors,
    AppTypography type,
    bool inline,
  ) {
    final tap = AppTapArea(
      onPressed: stat.onPressed,
      radius: BorderRadius.circular(context.appRadii.md),
      semanticLabel: '${stat.figure} ${stat.label}',
      dim: false,
      builder: (context, state) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: statHeight),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: <Widget>[
              Text(
                stat.figure,
                maxLines: 1,
                style: type.countLarge.copyWith(
                  fontSize: 16,
                  height: 20 / 16,
                  color: colors.textPrimary,
                ),
              ),
              const SizedBox(height: AppSpaceTokens.s2),
              Text(
                stat.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.caption.copyWith(color: colors.textPrimary),
              ),
            ],
          ),
        ),
      ),
    );
    return inline ? tap : Expanded(child: tap);
  }
}
