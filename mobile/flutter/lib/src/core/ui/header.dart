import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Header` style axis (18:223): a large title with eyebrow,
/// heading and subtitle, or an inline title between back and action.
enum AppHeaderStyle {
  largeTitle,
  inline,

  /// Home: a plus, the wordmark centred, the bell with its unread dot.
  home,

  /// Reels: a plus, the Reels / Following tabs, a filter; on media.
  reels,

  /// Profile: back, the @handle, more.
  profile,

  /// Chat: back, avatar with name and status, more.
  chat,

  /// Chat Group: back, stacked avatars with name and member count, more.
  chatGroup,
}

/// AppHeader — the Figma `Header` set (18:223), Platform iOS and Android.
/// iOS draws a bordered round back button and a centred inline title; Android
/// draws a plain back button and a left-aligned Space Grotesk title. The
/// large-title block is shared. [trailing] is the action slot (see
/// [AppHeaderAction]).
class AppHeader extends StatelessWidget {
  const AppHeader({
    this.style = AppHeaderStyle.inline,
    this.title,
    this.eyebrow,
    this.heading,
    this.subtitle,
    this.onBack,
    this.backLabel,
    this.trailing,
    this.platform,
    this.leading,
    this.center,
    this.bottom,
    super.key,
  }) : assert(onBack == null || backLabel != null, 'backLabel is required');

  final AppHeaderStyle style;

  /// Inline: the bar title. Large title: the small title between back and
  /// action (iOS only; Android has none).
  final String? title;

  /// Large title: the accent eyebrow line.
  final String? eyebrow;

  /// Large title: the 26 px heading.
  final String? heading;

  /// Large title: the secondary subtitle.
  final String? subtitle;

  /// The back button; hidden when null.
  final VoidCallback? onBack;
  final String? backLabel;

  /// The action slot; hidden when null.
  final Widget? trailing;
  final AppPlatform? platform;

  /// Home and Reels: the left control (the create plus).
  final Widget? leading;

  /// Home, Reels, Chat and Chat Group: the centre content (wordmark,
  /// tabs, or a [ChatHeaderIdentity]).
  final Widget? center;

  /// A row under the bar (Home draws its Following / For You tabs here).
  final Widget? bottom;

  bool get _social =>
      style != AppHeaderStyle.largeTitle && style != AppHeaderStyle.inline;

  Widget _buildSocial(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    final typography = Theme.of(context).extension<AppTypography>()!;
    final ios = AppPlatform.resolve(context, platform).isIos;
    final onMedia = style == AppHeaderStyle.reels;
    final ink = onMedia ? colors.textOnMedia : colors.textPrimary;
    final back = onBack == null
        ? null
        : AppIconButton(
            icon: ios ? AppIcons.chevronLeft : AppIcons.arrowBack,
            plain: true,
            iconColor: ink,
            onPressed: onBack,
            semanticLabel: backLabel!,
          );
    final lead = leading ?? back;
    final mid =
        center ??
        (title == null
            ? null
            : Text(
                title!,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    (style == AppHeaderStyle.profile
                            ? typography.barTitle
                            : typography.bodyStrong)
                        .copyWith(color: ink),
              ));
    final centred =
        ios || style == AppHeaderStyle.home || style == AppHeaderStyle.reels;
    final bar = SizedBox(
      height: 48,
      child: Row(
        children: <Widget>[
          SizedBox(width: centred ? 52 : null, child: lead),
          if (centred)
            Expanded(child: Center(child: mid))
          else
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(left: AppSpaceTokens.s4),
                child: Align(alignment: Alignment.centerLeft, child: mid),
              ),
            ),
          SizedBox(
            width: centred ? 52 : null,
            child: Align(alignment: Alignment.centerRight, child: trailing),
          ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[bar, ?bottom],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_social) return _buildSocial(context);
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    final resolved = AppPlatform.resolve(context, platform);
    final ios = resolved.isIos;
    final inline = style == AppHeaderStyle.inline;

    final back = onBack == null
        ? null
        : AppIconButton(
            icon: ios ? AppIcons.chevronLeft : AppIcons.arrowBack,
            plain: !ios,
            onPressed: onBack,
            semanticLabel: backLabel!,
          );
    final slotHeight = ios ? 40.0 : 48.0;
    const iosSlotWidth = 80.0;

    final Widget nav;
    if (ios) {
      nav = Row(
        children: <Widget>[
          SizedBox(
            width: iosSlotWidth,
            height: slotHeight,
            child: Align(alignment: Alignment.centerLeft, child: back),
          ),
          Expanded(
            child: Text(
              title ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: typography.bodyStrong.copyWith(color: colors.textPrimary),
            ),
          ),
          SizedBox(
            width: iosSlotWidth,
            height: slotHeight,
            child: Align(alignment: Alignment.centerRight, child: trailing),
          ),
        ],
      );
    } else {
      nav = Row(
        children: <Widget>[
          if (back != null)
            SizedBox(
              height: slotHeight,
              child: Align(alignment: Alignment.centerLeft, child: back),
            ),
          if (inline) ...<Widget>[
            const SizedBox(width: AppSpaceTokens.s12),
            Expanded(
              child: Text(
                title ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: typography.heading.copyWith(color: colors.textPrimary),
              ),
            ),
          ] else
            const Spacer(),
          SizedBox(
            height: slotHeight,
            child: Align(alignment: Alignment.centerRight, child: trailing),
          ),
        ],
      );
    }

    final headingBlock = inline
        ? null
        : Padding(
            padding: EdgeInsets.symmetric(
              horizontal: ios ? 0 : AppSpaceTokens.s8,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                if (eyebrow != null)
                  Text(
                    eyebrow!,
                    style: typography.label.copyWith(
                      color: colors.accentPressed,
                    ),
                  ),
                if (heading != null) ...<Widget>[
                  const SizedBox(height: AppSpaceTokens.s4),
                  Text(
                    heading!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: typography.title.copyWith(color: colors.textPrimary),
                  ),
                ],
                if (subtitle != null) ...<Widget>[
                  const SizedBox(height: AppSpaceTokens.s4),
                  Text(
                    subtitle!,
                    style: typography.body.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ],
            ),
          );

    return Padding(
      padding: EdgeInsets.fromLTRB(
        ios ? AppSpaceTokens.s20 : AppSpaceTokens.s12,
        AppSpaceTokens.s8,
        ios ? AppSpaceTokens.s20 : AppSpaceTokens.s12,
        inline && !ios ? AppSpaceTokens.s8 : AppSpaceTokens.s12,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          nav,
          if (headingBlock != null) ...<Widget>[
            const SizedBox(height: AppSpaceTokens.s8),
            headingBlock,
          ],
        ],
      ),
    );
  }
}

/// The Figma header `Action` (48:1116): accent text in a 40 px tall control.
/// iOS is Button style bold 15; Android is Body Strong 14.
class AppHeaderAction extends StatelessWidget {
  const AppHeaderAction({
    required this.label,
    required this.onPressed,
    this.platform,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final AppPlatform? platform;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radii = theme.extension<AppRadii>()!;
    final typography = theme.extension<AppTypography>()!;
    final ios = AppPlatform.resolve(context, platform).isIos;
    final radius = BorderRadius.circular(ios ? radii.md : radii.full);

    return AppPressable(
      onPressed: onPressed,
      builder: (context, state) => appDim(
        state,
        SizedBox(
          height: 40,
          child: Stack(
            clipBehavior: Clip.none,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpaceTokens.s8,
                ),
                child: Center(
                  child: Text(
                    label,
                    maxLines: 1,
                    style: (ios ? typography.button : typography.bodyStrong)
                        .copyWith(color: colors.accentPressed),
                  ),
                ),
              ),
              ...appControlOverlays(context, state, radius: radius),
            ],
          ),
        ),
      ),
    );
  }
}

/// ChatHeaderIdentity — the centre of the Chat and Chat Group headers: an
/// avatar (or two stacked for a group), the name in Body Strong and a
/// status line such as "Active now" or "4 members".
class ChatHeaderIdentity extends StatelessWidget {
  const ChatHeaderIdentity({
    required this.name,
    required this.status,
    required this.image,
    this.secondImage,
    this.group = false,
    this.onPressed,
    super.key,
  });

  final String name;
  final String status;
  final ImageProvider<Object>? image;
  final ImageProvider<Object>? secondImage;
  final bool group;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    final typography = Theme.of(context).extension<AppTypography>()!;
    return AppPressable(
      onPressed: onPressed,
      semanticLabel: '$name, $status',
      excludeSemantics: true,
      builder: (context, state) => appDim(
        state,
        Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (group)
              SizedBox(
                width: 44,
                height: 36,
                child: Stack(
                  children: <Widget>[
                    Positioned(
                      left: 0,
                      child: Avatar(
                        name: name,
                        size: AvatarSize.s32,
                        image: image,
                      ),
                    ),
                    Positioned(
                      right: 0,
                      bottom: 0,
                      child: Avatar(
                        name: name,
                        size: AvatarSize.xs,
                        image: secondImage,
                      ),
                    ),
                  ],
                ),
              )
            else
              Avatar(name: name, size: AvatarSize.s32, image: image),
            const SizedBox(width: AppSpaceTokens.s8),
            Flexible(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: typography.bodyStrong.copyWith(
                      color: colors.textPrimary,
                    ),
                  ),
                  Text(
                    status,
                    maxLines: 1,
                    style: typography.caption.copyWith(
                      color: colors.textSecondary,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
