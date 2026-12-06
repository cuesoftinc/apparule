import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:material_ui/material_ui.dart';

/// AppScreen — the screen recipe the Figma app frames share: the ground
/// colour, the [AppHeader] (large title with eyebrow, heading and subtitle,
/// or inline), a scrolling [body] and the pinned `Actions` block (20 px side
/// padding, 12 px between buttons, 8 px above) sitting 34 px (iOS) or 24 px
/// (Android) above the bottom edge, the Figma home indicator zone.
class AppScreen extends StatelessWidget {
  const AppScreen({
    required this.body,
    this.title,
    this.eyebrow,
    this.heading,
    this.subtitle,
    this.onBack,
    this.backLabel,
    this.headerAction,
    this.headerActionWidth = 80,
    this.actions = const <Widget>[],
    this.bottomBar,
    this.platform,
    super.key,
  });

  /// The scrolling content under the header.
  final Widget body;

  /// The bar title when [heading] is null.
  final String? title;
  final String? eyebrow;

  /// The bar title; with [eyebrow] or [subtitle] a page lead sits under it.
  final String? heading;
  final String? subtitle;
  final VoidCallback? onBack;
  final String? backLabel;

  /// The header action slot, usually an `AppHeaderAction`.
  final Widget? headerAction;

  /// The inline header's side slots grow to this when a text action is longer
  /// than 80 px.
  final double headerActionWidth;

  /// Pinned buttons under the body, drawn in the Figma `Actions` block.
  final List<Widget> actions;

  /// A custom pinned bar (for example a composer) instead of [actions].
  final Widget? bottomBar;
  final AppPlatform? platform;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;

    return Scaffold(
      backgroundColor: context.pageGround,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: <Widget>[
            AppHeader(
              style: heading == null
                  ? AppHeaderStyle.inline
                  : AppHeaderStyle.largeTitle,
              title: title,
              eyebrow: eyebrow,
              heading: heading,
              subtitle: subtitle,
              onBack: onBack,
              backLabel: backLabel,
              trailing: headerAction,
              trailingWidth: headerActionWidth,
              platform: platform,
            ),
            Expanded(
              child: bottomBar == null && actions.isEmpty
                  ? body
                  : MediaQuery.removePadding(
                      context: context,
                      removeBottom: true,
                      child: body,
                    ),
            ),
            if (bottomBar != null)
              bottomBar!
            else if (actions.isNotEmpty)
              SafeArea(
                top: false,
                minimum: EdgeInsets.only(
                  bottom: AppPlatform.resolve(context, platform).isIos
                      ? 34
                      : 24,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpaceTokens.s20,
                    AppSpaceTokens.s8,
                    AppSpaceTokens.s20,
                    0,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: AppSpaceTokens.s12,
                    children: actions,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// AppLoadFailed — the error state of a screen: a quiet alert glyph, one
/// line and a secondary retry button, centred in the body.
class AppLoadFailed extends StatelessWidget {
  const AppLoadFailed({
    required this.message,
    required this.retryLabel,
    required this.onRetry,
    super.key,
  });

  final String message;
  final String retryLabel;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final typography = theme.extension<AppTypography>()!;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(AppSpaceTokens.s24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: AppSpaceTokens.s12,
          children: <Widget>[
            Icon(AppIcons.alert, size: 28, color: colors.stateDanger),
            Text(
              message,
              textAlign: TextAlign.center,
              style: typography.body.copyWith(color: colors.textSecondary),
            ),
            Button(
              label: retryLabel,
              kind: ButtonKind.secondary,
              onPressed: onRetry,
            ),
          ],
        ),
      ),
    );
  }
}

/// AppBone — a shimmering placeholder block of a known [height], so a loading
/// state can mirror the loaded layout.
class AppBone extends StatelessWidget {
  const AppBone({
    required this.height,
    this.width,
    this.circle = false,
    super.key,
  });

  final double height;
  final double? width;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final radii = Theme.of(context).extension<AppRadii>()!;
    return ClipRRect(
      borderRadius: BorderRadius.circular(circle ? radii.full : radii.lg),
      child: SizedBox(height: height, width: width, child: const Skeleton()),
    );
  }
}
