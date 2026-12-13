import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/brand_wordmark.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/icon_button.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

/// The Figma `AppBar` set's `kind` axis (85:994).
enum AppTopBarKind {
  /// Root screens — wordmark + trailing action slot.
  root,

  /// Sub screens — the Figma inline [AppHeader]: back, title, trailing slot.
  sub,

  /// Over-media chrome — transparent over a black→transparent scrim; raw
  /// white content is the documented on-media token exception.
  overMedia,
}

/// AppTopBar — the Figma `AppBar` set (85:994; file name canonical, class
/// renamed off Material's `AppBar`). Consumed by every C-frame except the
/// full-bleed C6 camera/processing frames and C1/C1b.
///
/// Sub screens draw the Figma [AppHeader] inline style (centred title on iOS
/// and Android). Notch-aware like Material's `AppBar`: the surface
/// extends up behind the status bar while the content row insets below it;
/// [preferredSize] stays the content height because `Scaffold` adds the
/// top padding to the slot itself.
class AppTopBar extends StatelessWidget implements PreferredSizeWidget {
  const AppTopBar({
    this.kind = AppTopBarKind.root,
    this.title,
    this.onBack,
    this.trailing,
    this.platform,
    super.key,
  });

  final AppTopBarKind kind;

  /// Root: the wordmark's accessible name. Sub/over-media: the centred
  /// screen title.
  final String? title;

  /// Sub/over-media: the chevron-left back action.
  final VoidCallback? onBack;

  /// Trailing action slot.
  final Widget? trailing;

  /// Header drawing for [AppTopBarKind.sub]; the theme platform when null.
  final AppPlatform? platform;

  /// Sub bars are the inline header's own height (44 iOS, 52 Android) plus
  /// the hairline, so the title sits where Figma puts it.
  @override
  Size get preferredSize => Size.fromHeight(switch (kind) {
    AppTopBarKind.sub => _subIsIos ? 45 : 53,
    _ => 56,
  });

  bool get _subIsIos => switch (platform) {
    AppPlatform.ios => true,
    AppPlatform.android => false,
    null =>
      defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.macOS,
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;

    final overMedia = kind == AppTopBarKind.overMedia;
    final contentColor = overMedia ? colors.textOnMedia : colors.textPrimary;

    final trailingWidget = trailing != null
        ? IconTheme.merge(
            data: IconThemeData(color: contentColor),
            child: trailing!,
          )
        : null;

    final Widget content;
    if (kind == AppTopBarKind.root) {
      // Figma master: the root brand bar keeps the left-aligned wordmark
      // in flow — exempt from title centering.
      content = Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
        child: Row(
          children: <Widget>[
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: BrandWordmark(
                  height: 26,
                  kind: BrandWordmarkKind.app,
                  semanticsLabel: title,
                ),
              ),
            ),
            if (trailingWidget != null)
              Padding(
                padding: const EdgeInsetsDirectional.only(
                  start: AppSpaceTokens.s8,
                ),
                child: trailingWidget,
              ),
          ],
        ),
      );
    } else if (overMedia) {
      content = Padding(
        padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s16),
        child: Row(
          children: <Widget>[
            if (onBack != null)
              AppIconButton(
                icon: AppIcons.chevronLeft,
                plain: true,
                iconColor: contentColor,
                onPressed: onBack,
                semanticLabel: context.l10n.signInBack,
              ),
            Expanded(
              child: Text(
                title ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: typography.bodyStrong.copyWith(color: contentColor),
              ),
            ),
            ?trailingWidget,
          ],
        ),
      );
    } else {
      content = Align(
        alignment: Alignment.topCenter,
        child: AppHeader(
          title: title,
          onBack: onBack,
          backLabel: context.l10n.screenBackLabel,
          trailing: trailingWidget,
          platform: platform,
        ),
      );
    }

    return DecoratedBox(
      decoration: overMedia
          ? const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: <Color>[
                  AppFixedColors.scrimTop,
                  AppFixedColors.scrimTopClear,
                ],
              ),
            )
          : BoxDecoration(
              color: colors.bgGround,
              border: Border(bottom: BorderSide(color: colors.lineHairline)),
            ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: preferredSize.height - (overMedia ? 0 : 1),
          child: content,
        ),
      ),
    );
  }
}
