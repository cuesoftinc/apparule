import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Profile Header` Kind axis (528:4038).
enum ProfileHeaderKind { own, designer }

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

/// ProfileHeader — the Figma `Profile Header` set (528:4038): XL avatar
/// with the story ring, three stats (Looks, Followers, Following), name,
/// bio, a meta line (city, Made to Measure, lead time) and the buttons.
/// Own: Edit Profile and Share Profile. Designer: Follow (or Following)
/// and Message. Platform changes the button radius (iOS 12, Android pill).
class ProfileHeader extends StatelessWidget {
  const ProfileHeader({
    required this.kind,
    required this.name,
    required this.image,
    required this.stats,
    required this.primaryLabel,
    required this.onPrimary,
    required this.secondaryLabel,
    required this.onSecondary,
    this.bio,
    this.meta,
    this.hasStory = false,
    this.following = false,
    this.onAvatar,
    this.platform,
    super.key,
  });

  final ProfileHeaderKind kind;
  final String name;
  final ImageProvider<Object>? image;
  final List<ProfileStat> stats;
  final String? bio;
  final String? meta;
  final bool hasStory;

  /// Designer: the viewer follows this designer, so the primary button is
  /// the quiet "Following".
  final bool following;
  final String primaryLabel;
  final VoidCallback? onPrimary;
  final String secondaryLabel;
  final VoidCallback? onSecondary;
  final VoidCallback? onAvatar;
  final AppPlatform? platform;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final designer = kind == ProfileHeaderKind.designer;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s16,
        AppSpaceTokens.s8,
        AppSpaceTokens.s16,
        AppSpaceTokens.s12,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              AppTapArea(
                onPressed: onAvatar,
                radius: BorderRadius.circular(context.appRadii.full),
                semanticLabel: name,
                dim: false,
                builder: (context, state) => Avatar(
                  name: name,
                  size: AvatarSize.s96,
                  image: image,
                  ring: hasStory ? AvatarRing.gradient : AvatarRing.none,
                ),
              ),
              const SizedBox(width: AppSpaceTokens.s16),
              Expanded(
                child: Row(
                  children: <Widget>[
                    for (final stat in stats)
                      Expanded(
                        child: AppTapArea(
                          onPressed: stat.onPressed,
                          radius: BorderRadius.circular(context.appRadii.md),
                          semanticLabel: '${stat.figure} ${stat.label}',
                          dim: false,
                          builder: (context, state) => Column(
                            children: <Widget>[
                              Text(
                                stat.figure,
                                style: type.countLarge.copyWith(
                                  color: colors.textPrimary,
                                ),
                              ),
                              Text(
                                stat.label,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: type.caption.copyWith(
                                  color: colors.textSecondary,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSpaceTokens.s12),
          Text(name, style: type.name.copyWith(color: colors.textPrimary)),
          if (bio != null)
            Text(bio!, style: type.body.copyWith(color: colors.textPrimary)),
          if (meta != null)
            Padding(
              padding: const EdgeInsets.only(top: AppSpaceTokens.s2),
              child: Row(
                children: <Widget>[
                  Icon(AppIcons.link, size: 14, color: colors.textSecondary),
                  const SizedBox(width: AppSpaceTokens.s4),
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
            ),
          const SizedBox(height: AppSpaceTokens.s12),
          Row(
            children: <Widget>[
              Expanded(
                child: Button(
                  label: primaryLabel,
                  onPressed: onPrimary,
                  kind: designer && following
                      ? ButtonKind.secondary
                      : designer
                      ? ButtonKind.primary
                      : ButtonKind.secondary,
                  expand: true,
                  platform: platform,
                ),
              ),
              const SizedBox(width: AppSpaceTokens.s8),
              Expanded(
                child: Button(
                  label: secondaryLabel,
                  onPressed: onSecondary,
                  kind: ButtonKind.secondary,
                  expand: true,
                  platform: platform,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
