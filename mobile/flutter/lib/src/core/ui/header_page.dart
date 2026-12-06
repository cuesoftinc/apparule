import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/pane_back.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:material_ui/material_ui.dart';

/// AppHeaderPage — the Figma page recipe of the Settings frames (562:21420):
/// ground colour, the inline [AppHeader] under the status bar, a body
/// that fills the middle and an optional [actions] stack pinned above the
/// home indicator (16 px sides, 12 px gap). The body runs to the bottom edge
/// of the screen and its scroller pads for the home indicator with
/// `appScrollPadding`; content eases out under the header instead of being
/// cut on a hard edge.
class AppHeaderPage extends StatelessWidget {
  const AppHeaderPage({
    required this.heading,
    required this.backLabel,
    required this.body,
    this.title,
    this.eyebrow,
    this.subtitle,
    this.onBack,
    this.trailing,
    this.surface = false,
    this.background,
    this.actions = const <Widget>[],
    super.key,
  });

  final String heading;

  /// The bar title when [heading] is empty.
  final String? title;
  final String? eyebrow;
  final String? subtitle;
  final VoidCallback? onBack;
  final String backLabel;
  final Widget? trailing;
  final Widget body;

  /// The Settings frames draw on the Surface fill, not the Ground.
  final bool surface;

  /// A ground of its own, over [surface] and the page ground.
  final Color? background;

  /// Buttons stacked at the foot of the page.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).extension<AppColors>()!;

    return Scaffold(
      backgroundColor:
          background ?? (surface ? colors.bgSurface : context.pageGround),
      body: SafeArea(
        bottom: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            AppHeader(
              style: AppHeaderStyle.largeTitle,
              title: title,
              eyebrow: eyebrow,
              heading: heading,
              subtitle: subtitle,
              onBack: PaneBack.inPane(context) ? null : onBack,
              backLabel: backLabel,
              trailing: trailing,
            ),
            Expanded(
              child: AppScrollEdgeFade(
                child: actions.isEmpty
                    ? body
                    : MediaQuery.removePadding(
                        context: context,
                        removeBottom: true,
                        child: body,
                      ),
              ),
            ),
            if (actions.isNotEmpty)
              SafeArea(
                top: false,
                minimum: EdgeInsets.only(
                  bottom: AppPlatform.resolve(context).isIos ? 34 : 24,
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(
                    AppSpaceTokens.s16,
                    AppSpaceTokens.s8,
                    AppSpaceTokens.s16,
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
