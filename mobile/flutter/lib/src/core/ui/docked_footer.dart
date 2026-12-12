import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/action_group.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// DockedFooterHost — a body with a footer docked under it, as Instagram
/// docks the comment field, the message composer and a form's Next: the body
/// ends where the footer starts (nothing scrolls behind it), the footer is an
/// opaque surface the colour of the page with a hairline on its top edge, and
/// it fills the home-indicator inset below. With the keyboard up the footer
/// rides on top of it.
///
/// The host owns no Scaffold: place it in a Scaffold with
/// `resizeToAvoidBottomInset: false`. Only the tab bar and the top bar float.
class DockedFooterHost extends StatelessWidget {
  const DockedFooterHost({
    required this.body,
    required this.footer,
    this.ground,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppLayoutTokens.barMargin,
      vertical: AppSpaceTokens.s8,
    ),
    super.key,
  });

  final Widget body;

  /// The footer's content (an action bar, a composer with its strips).
  final Widget footer;

  /// The footer's surface; the page ground when null. Pass the sheet's own
  /// colour inside a sheet.
  final Color? ground;

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    final inset = keyboard > 0 ? 0.0 : media.viewPadding.bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboard),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: MediaQuery(
              data: media.copyWith(
                viewInsets: media.viewInsets.copyWith(bottom: 0),
                padding: media.padding.copyWith(bottom: 0),
                viewPadding: media.viewPadding.copyWith(bottom: 0),
              ),
              child: body,
            ),
          ),
          DockedFooter(
            ground: ground,
            padding: padding,
            safeBottom: inset,
            child: footer,
          ),
        ],
      ),
    );
  }
}

/// DockedFooter — the one opaque footer surface: the page colour, a hairline
/// on top and the home-indicator inset below.
class DockedFooter extends StatelessWidget {
  const DockedFooter({
    required this.child,
    this.ground,
    this.padding = const EdgeInsets.symmetric(
      horizontal: AppLayoutTokens.barMargin,
      vertical: AppSpaceTokens.s8,
    ),
    this.safeBottom = 0,
    super.key,
  });

  final Widget child;
  final Color? ground;
  final EdgeInsetsGeometry padding;
  final double safeBottom;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: ground ?? context.pageGround,
        border: Border(top: BorderSide(color: colors.lineHairline)),
      ),
      child: Padding(
        padding: padding.add(EdgeInsets.only(bottom: safeBottom)),
        child: Center(heightFactor: 1, child: child),
      ),
    );
  }
}

/// DockedActionBar — the one bar of a screen's primary actions (Try On,
/// Order, Save, Continue): the existing [Button]s in a docked footer. Place it
/// as the `footer` of a `DockedFooterHost` (`AppScreen` does this for its
/// `actions`).
///
/// [DockedActionBar.new] takes the actions in reading order, stacked;
/// [DockedActionBar.group] lays them out by the [ActionGroup] rules (the
/// filled primary, the outline secondaries side by side under it; one line
/// at the end on a tablet window). Every button in the bar is a 48 dp target.
class DockedActionBar extends StatelessWidget {
  const DockedActionBar({required List<Widget> this.actions, super.key})
    : primary = null,
      secondaries = const <Button>[];

  const DockedActionBar.group({
    required Widget this.primary,
    this.secondaries = const <Button>[],
    super.key,
  }) : actions = null;

  final List<Widget>? actions;
  final Widget? primary;
  final List<Button> secondaries;

  @override
  Widget build(BuildContext context) {
    final content = actions != null
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: AppSpaceTokens.s8,
            children: actions!,
          )
        : ActionGroup(primary: primary!, secondaries: secondaries);
    return Padding(
      // The footer's 16 and these 4 make the button the page's 362 px
      // between its 20 px margins.
      padding: const EdgeInsets.symmetric(horizontal: AppSpaceTokens.s4),
      child: ButtonTouchTarget(child: content),
    );
  }
}
