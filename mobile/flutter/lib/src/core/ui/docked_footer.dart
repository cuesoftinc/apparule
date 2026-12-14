import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// DockedFooterHost — a body with a footer docked under it, as Instagram
/// docks the comment field in its comments sheet: the body ends where the
/// footer starts (nothing scrolls behind it), the footer is an
/// opaque surface the colour of the page with a hairline on its top edge, and
/// it fills the home-indicator inset below. With the keyboard up the footer
/// rides on top of it.
///
/// The host owns no Scaffold: place it in a Scaffold with
/// `resizeToAvoidBottomInset: false`. Only comment inputs (and the Android
/// chat composer) and a multi-step flow's actions (`AppActionPlacement.footer`)
/// dock; other pages end with their actions instead.
class DockedFooterHost extends StatelessWidget {
  const DockedFooterHost({
    required this.body,
    required this.footer,
    this.ground,
    this.padding = defaultPadding,
    super.key,
  });

  /// A composer's padding: the bar margin at the sides, 8 above and below.
  static const EdgeInsets defaultPadding = EdgeInsets.symmetric(
    horizontal: AppLayoutTokens.barMargin,
    vertical: AppSpaceTokens.s8,
  );

  final Widget body;

  /// The footer's content (a composer with its strips).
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
        border: rowHairline(colors, top: true),
      ),
      child: Padding(
        padding: padding.add(EdgeInsets.only(bottom: safeBottom)),
        child: Center(heightFactor: 1, child: child),
      ),
    );
  }
}
