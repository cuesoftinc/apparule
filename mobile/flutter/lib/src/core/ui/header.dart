import 'dart:math' as math;

import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/floating_glass.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:apparule/src/core/ui/page_lead.dart';
import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/scrolled_under.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/user_text.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Header` style axis (18:223): an inline title between back and
/// action. [largeTitle] keeps the older call shape (eyebrow, heading,
/// subtitle) and draws the inline header with an [AppPageLead] under it, the
/// way the Figma screens do.
enum AppHeaderStyle {
  largeTitle,
  inline,

  /// Home: the wordmark at the left, then the plus, the bell with its unread
  /// dot and Messages at the right.
  home,

  /// Reels: a plus, the Reels / Following tabs, a filter; on media.
  reels,

  /// Profile: back, the @handle, more.
  profile,

  /// Chat: back, avatar with name and status, more.
  chat,

  /// Chat Group: back, stacked avatars with name and member count, more.
  chatGroup,

  /// Over a picture or video (story creator and viewer, Reel and Live
  /// capture, full-screen media): the same three slots in on-media ink, no
  /// surface of its own.
  onMedia,
}

/// AppHeader — the Figma `Header` set (18:223), Platform iOS and Android.
/// Both platforms centre the inline title between two 80 px slots (owner,
/// 5 Dec 2026: titles centred on Android too); iOS is 44 px tall with 20 px
/// sides, Android 52 px with 12 px sides and a 2 px top and bottom.
/// [trailing] is the action slot (see [AppHeaderAction]).
class AppHeader extends StatelessWidget {
  const AppHeader({
    this.style = AppHeaderStyle.inline,
    this.title,
    this.eyebrow,
    this.heading,
    this.subtitle,
    this.subtitleMaxLines,
    this.onBack,
    this.backLabel,
    this.trailing,
    this.trailingWidth = 80,
    this.sideSlot = AppLayoutTokens.touchTarget,
    this.platform,
    this.leading,
    this.center,
    this.bottom,
    super.key,
  }) : assert(onBack == null || backLabel != null, 'backLabel is required');

  final AppHeaderStyle style;

  /// Inline: the bar title. Large title: the bar title when [heading] is
  /// null.
  final String? title;

  /// Large title: the page lead's first line, under the bar.
  final String? eyebrow;

  /// Large title: the bar title.
  final String? heading;

  /// Large title: the page lead's secondary line.
  final String? subtitle;

  /// Large title: lines the subtitle may take; all when null.
  final int? subtitleMaxLines;

  /// The back button; hidden when null.
  final VoidCallback? onBack;
  final String? backLabel;

  /// The action slot; hidden when null.
  final Widget? trailing;

  /// The inline header's two side slots are 80 px; a longer text action such
  /// as Receipts asks for more, on both sides, so the title stays centred.
  final double trailingWidth;

  /// Home, Reels and Profile: the width of each side slot. Home asks for two
  /// 48 px controls on the right (heart, messages) and keeps the wordmark
  /// centred by giving the left slot the same width.
  final double sideSlot;
  final AppPlatform? platform;

  /// Home and Reels: the left control (the create plus).
  final Widget? leading;

  /// Home, Reels, Chat and Chat Group: the centre content (wordmark,
  /// tabs, or a [ChatHeaderIdentity]).
  final Widget? center;

  /// A row under the bar (Home draws its Following / For You tabs here).
  final Widget? bottom;

  /// [trailing], a round glass chip on iOS when it is an icon button (the
  /// chat's more, the inbox's compose), as iPhone Instagram draws every
  /// header action (captures 05, 06). Not over media.
  Widget? _chipped(BuildContext context) {
    final action = trailing;
    if (action is! AppIconButton || style == AppHeaderStyle.reels) {
      return action;
    }
    return _glassRound(context, platform, action);
  }

  bool get _social =>
      style != AppHeaderStyle.largeTitle && style != AppHeaderStyle.inline;

  /// Every top bar's leading and trailing control sits [AppLayoutTokens
  /// .topBarInset] in from the edge, in a [AppLayoutTokens.touchTarget]
  /// box centred on the row's [AppLayoutTokens.topBarHeight].
  Widget _slot(Widget? child, {required bool end, double? width}) => SizedBox(
    width: width ?? sideSlot,
    height: AppLayoutTokens.topBarHeight,
    child: Align(
      alignment: end
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: child,
    ),
  );

  /// The Figma chat `Header` (538:27627): 56 px on the surface with a
  /// hairline under it, the 44 px back button, the person or group and the
  /// 44 px more button, 4 px in from the left and 8 px from the right.
  Widget _buildChat(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.bgSurface,
        border: rowHairline(colors),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: IntrinsicHeight(
          child: Padding(
            padding: const EdgeInsetsDirectional.only(
              start: AppLayoutTokens.topBarInset,
              end: AppLayoutTokens.topBarInset,
            ),
            child: Row(
              spacing: AppSpaceTokens.s4,
              children: <Widget>[
                if (onBack != null)
                  AppBackButton(
                    platform: platform,
                    onPressed: onBack,
                    semanticLabel: backLabel!,
                  )
                else
                  const SizedBox(width: AppLayoutTokens.touchTarget),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: center,
                  ),
                ),
                ?_chipped(context),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSocial(BuildContext context) {
    if (style == AppHeaderStyle.chat || style == AppHeaderStyle.chatGroup) {
      return _buildChat(context);
    }
    final colors = Theme.of(context).extension<AppColors>()!;
    final typography = Theme.of(context).extension<AppTypography>()!;
    final onMedia =
        style == AppHeaderStyle.reels || style == AppHeaderStyle.onMedia;
    final chat =
        style == AppHeaderStyle.chat || style == AppHeaderStyle.chatGroup;
    final ink = onMedia ? colors.textOnMedia : colors.textPrimary;
    final back = onBack == null
        ? null
        : AppBackButton(
            platform: platform,
            onMedia: onMedia,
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
                textDirection: contentDirection(title!),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    (style == AppHeaderStyle.profile
                            ? typography.barTitle
                            : typography.bodyStrong)
                        .copyWith(color: ink),
              ));

    // Chat and Chat Group (765:87544): 56 px bar, 4 px left, 8 px right, 4 px
    // between back, identity and menu; the identity sits left on both
    // platforms.
    if (chat) {
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: IntrinsicHeight(
          child: Padding(
            padding: const EdgeInsetsDirectional.symmetric(
              horizontal: AppLayoutTokens.topBarInset,
            ),
            child: Row(
              spacing: AppSpaceTokens.s4,
              children: <Widget>[
                _slot(lead, end: false, width: AppLayoutTokens.touchTarget),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: mid,
                  ),
                ),
                _slot(
                  _chipped(context),
                  end: true,
                  width: AppLayoutTokens.touchTarget,
                ),
              ],
            ),
          ),
        ),
      );
    }

    // Over media: the leading control, the content from its left edge, the
    // actions at the right; the trailing slot is as wide as its controls.
    if (style == AppHeaderStyle.onMedia) {
      return Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: AppLayoutTokens.topBarInset,
        ),
        child: SizedBox(
          height: AppLayoutTokens.topBarHeight,
          // The actions are capped at what the leading slot leaves, so a
          // flexible one (the Sponsored chip) shortens rather than overflows
          // on a narrow phone.
          child: LayoutBuilder(
            builder: (context, box) => Row(
              children: <Widget>[
                _slot(lead, end: false, width: AppLayoutTokens.touchTarget),
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: mid,
                  ),
                ),
                if (trailing case final action?)
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: math.max(
                        0,
                        box.maxWidth - AppLayoutTokens.touchTarget,
                      ),
                    ),
                    child: action,
                  ),
              ],
            ),
          ),
        ),
      );
    }

    // Home, Reels and Profile centre their content between two 44 px slots on
    // both platforms. Home's row has 4 px sides (483:2538), Reels and Profile
    // 8 px (483:2602, 636:4418); Profile adds 4 px above and below around a
    // 44 px (iOS) or 48 px (Android) row.
    final profile = style == AppHeaderStyle.profile;
    const rowHeight = AppLayoutTokens.topBarHeight;
    // Home, Reels and Profile: the control at the left, the content centred,
    // the actions at the right (R16: Create, wordmark, heart and messages).
    final bar = SizedBox(
      height: rowHeight,
      child: Row(
        children: <Widget>[
          _slot(lead, end: false),
          Expanded(child: Center(child: mid)),
          _slot(_chipped(context), end: true),
        ],
      ),
    );
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: AppLayoutTokens.topBarInset,
        vertical: profile ? AppSpaceTokens.s4 : 0,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[bar, ?bottom],
      ),
    );
  }

  /// The header never grows past 1.5x text, so a pinned header leaves room
  /// for the page under it at the largest text sizes. Once the page scrolls
  /// under it, it takes a surface of its own ([ScrolledUnderSurface]); over
  /// media it never does.
  @override
  Widget build(BuildContext context) => ScrolledUnderSurface(
    enabled: style != AppHeaderStyle.onMedia && style != AppHeaderStyle.reels,
    platform: platform,
    child: MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.5,
      child: Builder(builder: _content),
    ),
  );

  Widget _content(BuildContext context) {
    if (_social) return _buildSocial(context);
    final resolved = AppPlatform.resolve(context, platform);
    final bar = _buildInline(
      context,
      resolved,
      back: onBack == null
          ? null
          : AppBackButton(
              platform: platform,
              onPressed: onBack,
              semanticLabel: backLabel!,
            ),
    );
    if (style == AppHeaderStyle.inline ||
        (eyebrow == null && subtitle == null)) {
      return bar;
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        bar,
        AppPageLead(
          eyebrow: eyebrow,
          subtitle: subtitle,
          subtitleMaxLines: subtitleMaxLines,
        ),
      ],
    );
  }
}

extension on AppHeader {
  /// The inline Figma `Header` (18:213 iOS, 36:750 Android): a 44 px back
  /// control, the 17 px Bar Title centred between two 80 px slots on both
  /// platforms (owner, 5 Dec 2026), and the trailing action slot.
  Widget _buildInline(
    BuildContext context,
    AppPlatform resolved, {
    required Widget? back,
  }) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;
    const slotHeight = AppLayoutTokens.topBarHeight;
    final fullSlot = trailingWidth < AppLayoutTokens.touchTarget
        ? AppLayoutTokens.touchTarget
        : trailingWidth;
    const inset = AppLayoutTokens.topBarInset;
    final text =
        (style == AppHeaderStyle.largeTitle ? heading : null) ?? title ?? '';
    final titleStyle = typography.barTitle.copyWith(color: colors.textPrimary);
    final titleText = _FitTitle(text: text, style: titleStyle);
    Widget row(double slot) => Row(
      children: <Widget>[
        SizedBox(
          width: slot,
          height: slotHeight,
          child: ClipRect(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: back,
            ),
          ),
        ),
        Expanded(child: titleText),
        SizedBox(
          width: slot,
          height: slotHeight,
          child: ClipRect(
            child: Align(
              alignment: AlignmentDirectional.centerEnd,
              child: _chipped(context),
            ),
          ),
        ),
      ],
    );
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: inset,
        vertical: resolved.isIos ? 0 : AppSpaceTokens.s2,
      ),
      // A pane mid-transition can be narrower than the two slots: they
      // share what is there (a third each at most) and never overflow.
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Both slots are as wide as the wider control (so the title stays
          // centred) and no wider: a back button alone takes 44 px, not 80.
          final want = trailing != null
              ? fullSlot
              : (back != null ? AppLayoutTokens.touchTarget : 0.0);
          final room = constraints.maxWidth / 3;
          final slot = want < room ? want : room;
          if (context.windowClass.isCompact) return row(slot);
          return row(
            _paneSlot(
              context,
              text,
              titleStyle,
              room: constraints.maxWidth,
              slot: slot,
              floor: slot,
            ),
          );
        },
      ),
    );
  }
}

/// An iPad pane too narrow for the title between two full slots gives the
/// title the room the slots leave empty (down to [floor], what the back
/// or action needs), so a pane's title is never cut (C84). The slots stay
/// equal, so the title stays centred.
double _paneSlot(
  BuildContext context,
  String text,
  TextStyle? style, {
  required double room,
  required double slot,
  required double floor,
}) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: Directionality.of(context),
    textScaler: MediaQuery.textScalerOf(context),
    maxLines: 1,
  )..layout();
  final need = painter.width.ceilToDouble() + 1;
  painter.dispose();
  final fit = ((room - need) / 2).floorToDouble();
  return fit >= slot ? slot : (fit < floor ? floor : fit);
}

/// The centred bar title: one line that shrinks (down to 80 percent) before
/// it is cut with an ellipsis.
class _FitTitle extends StatelessWidget {
  const _FitTitle({required this.text, required this.style});

  final String text;
  final TextStyle style;

  static const double _floor = 0.8;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final need = painter.width;
        painter.dispose();
        final fit = constraints.maxWidth.isFinite && need > constraints.maxWidth
            ? (constraints.maxWidth / need).clamp(_floor, 1.0)
            : 1.0;
        final size = style.fontSize;
        return Text(
          text,
          textDirection: contentDirection(text),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: size == null ? style : style.copyWith(fontSize: size * fit),
        );
      },
    );
  }
}

/// The Figma header `Action` (48:1116): accent text in a 44 px tall control.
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
          height: 44,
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
      builder: (context, state) => _dimWhenTappable(
        enabled: onPressed != null,
        state: state,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            if (group)
              SizedBox(
                width: 44,
                height: 36,
                child: Stack(
                  children: <Widget>[
                    PositionedDirectional(
                      start: 0,
                      child: Avatar(
                        name: name,
                        size: AvatarSize.s32,
                        image: image,
                      ),
                    ),
                    PositionedDirectional(
                      end: 0,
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
            const SizedBox(width: AppSpaceTokens.s4),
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

/// Dims [child] with the pressed state only when it can be tapped: the chat
/// identity is plain text when it opens nothing.
Widget _dimWhenTappable({
  required bool enabled,
  required AppControlState state,
  required Widget child,
}) => enabled ? appDim(state, child) : child;

/// AppHeaderButton — the one leading or trailing control of every top bar: a
/// [AppLayoutTokens.touchTarget] square holding one glyph. On iOS it is a
/// round glass chip, as iPhone Instagram draws it; on Android and over media
/// ([onMedia], on-media ink) the bare glyph. [iconColor] is for ink on a
/// picture.
class AppHeaderButton extends StatelessWidget {
  const AppHeaderButton({
    required this.icon,
    required this.onPressed,
    required this.semanticLabel,
    this.platform,
    this.iconColor,
    this.onMedia = false,
    super.key,
  });

  final IconData icon;
  final VoidCallback? onPressed;
  final String semanticLabel;
  final AppPlatform? platform;
  final Color? iconColor;
  final bool onMedia;

  @override
  Widget build(BuildContext context) {
    return _glassRound(
      context,
      platform,
      onMedia: onMedia,
      AppIconButton(
        icon: icon,
        plain: true,
        size: AppIconButtonSize.l,
        iconColor:
            iconColor ?? (onMedia ? context.appColors.textOnMedia : null),
        onPressed: onPressed,
        semanticLabel: semanticLabel,
      ),
    );
  }
}

/// AppBackButton — the one back button: the chevron on iOS, the arrow on
/// Android.
class AppBackButton extends StatelessWidget {
  const AppBackButton({
    required this.onPressed,
    required this.semanticLabel,
    this.platform,
    this.iconColor,
    this.onMedia = false,
    super.key,
  });

  final VoidCallback? onPressed;
  final String semanticLabel;
  final AppPlatform? platform;
  final Color? iconColor;
  final bool onMedia;

  @override
  Widget build(BuildContext context) => AppHeaderButton(
    icon: AppPlatform.resolve(context, platform).isIos
        ? AppIcons.chevronLeft
        : AppIcons.arrowBack,
    onPressed: onPressed,
    semanticLabel: semanticLabel,
    platform: platform,
    iconColor: iconColor,
    onMedia: onMedia,
  );
}

/// AppCloseButton — the one close control of a top bar: the X in the leading
/// slot of a full-screen flow.
class AppCloseButton extends StatelessWidget {
  const AppCloseButton({
    required this.onPressed,
    required this.semanticLabel,
    this.platform,
    this.onMedia = true,
    super.key,
  });

  final VoidCallback? onPressed;
  final String semanticLabel;
  final AppPlatform? platform;
  final bool onMedia;

  @override
  Widget build(BuildContext context) => AppHeaderButton(
    icon: AppIcons.close,
    onPressed: onPressed,
    semanticLabel: semanticLabel,
    platform: platform,
    onMedia: onMedia,
  );
}

/// On iOS a header button is a round chip of native Liquid Glass, as iPhone
/// Instagram draws its back button (captures 04, 05, 114); Android keeps the
/// bare glyph. Not over media, where the glyph sits on the picture.
Widget _glassRound(
  BuildContext context,
  AppPlatform? platform,
  Widget button, {
  bool onMedia = false,
}) {
  if (onMedia || !AppPlatform.resolve(context, platform).isIos) return button;
  final colors = context.appColors;
  return DecoratedBox(
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: colors.lineHairline),
      boxShadow: <BoxShadow>[
        BoxShadow(
          color: colors.overlayShadow.withValues(alpha: 0.14),
          blurRadius: 6,
          offset: const Offset(0, 1),
        ),
      ],
    ),
    child: FloatingGlass(
      native: true,
      shadow: false,
      platform: platform,
      child: SizedBox.square(
        dimension: AppLayoutTokens.touchTarget,
        child: button,
      ),
    ),
  );
}

/// The top-bar action of a form: a check in the header's trailing slot,
/// labelled for the screen reader with the action's name. The form's primary
/// action moves here from a pinned bottom button. Disabled it is a quiet
/// glass chip (a round glass chip on iOS) with a readable grey check; once the
/// form is valid it is a filled accent disc with a white check, as Instagram's
/// Done turns blue.
class AppTopBarAction extends StatelessWidget {
  const AppTopBarAction({
    required this.label,
    required this.onPressed,
    this.loading = false,
    this.platform,
    super.key,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool loading;
  final AppPlatform? platform;

  static const double _disc = 36;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final enabled = onPressed != null && !loading;
    final Widget button;
    if (loading) {
      button = Semantics(
        label: label,
        child: SizedBox.square(
          dimension: AppLayoutTokens.touchTarget,
          child: Icon(
            AppIcons.check,
            size: 22,
            color: colors.textSecondary,
          ),
        ),
      );
    } else if (enabled) {
      button = AppPressable(
        onPressed: onPressed,
        semanticLabel: label,
        excludeSemantics: true,
        builder: (context, state) => appDim(
          state,
          SizedBox.square(
            dimension: AppLayoutTokens.touchTarget,
            child: Center(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.accentDefault,
                  shape: BoxShape.circle,
                ),
                child: SizedBox.square(
                  dimension: _disc,
                  child: Icon(
                    AppIcons.check,
                    size: 20,
                    color: colors.textOnAccent,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    } else {
      button = Semantics(
        label: label,
        button: true,
        enabled: false,
        child: ExcludeSemantics(
          child: SizedBox.square(
            dimension: AppLayoutTokens.touchTarget,
            child: Icon(AppIcons.check, size: 22, color: colors.textSecondary),
          ),
        ),
      );
    }
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: enabled || loading
          ? button
          : _glassRound(context, platform, button),
    );
  }
}
