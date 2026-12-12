import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:material_ui/material_ui.dart';

/// AppScreenInset — the room an `AppScreen` header floating over its body
/// takes at the top of the body, for the scrollers inside it. Zero while the
/// header is docked above the body. Reading it ([topOf], which
/// `appScrollPadding` does) tells the screen a scroller pads for its header,
/// the only kind of body the header floats over.
class AppScreenInset extends InheritedWidget {
  const AppScreenInset({
    required this.top,
    required this.onRead,
    required super.child,
    super.key,
  });

  final double top;
  final VoidCallback onRead;

  static double topOf(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScreenInset>();
    scope?.onRead();
    return scope?.top ?? 0;
  }

  @override
  bool updateShouldNotify(AppScreenInset oldWidget) => top != oldWidget.top;
}

/// [base] with the bottom system inset (home indicator, gesture bar, or the
/// floating tab bar; a `DockedFooterHost` body has none) and the top inset
/// of an `AppScreen` header floating over the body added, for a
/// scroller that runs to the edges of its screen: its first and last rows
/// rest clear of the bars while the list still scrolls behind them.
EdgeInsetsGeometry appScrollPadding(
  BuildContext context,
  EdgeInsetsGeometry base,
) => base.add(
  EdgeInsets.only(
    top: AppScreenInset.topOf(context),
    bottom: MediaQuery.paddingOf(context).bottom,
  ),
);

/// The room a centred state leaves at the bottom of a tab screen so it sits in
/// the gap above the floating tab bar: the bar's own height (the body inset
/// `AppShell` extends under it) and the 24 dp the Figma Tab Bar frame keeps
/// above the pill. Zero where the side rail replaces the bar.
double tabBarClearance(BuildContext context) => context.windowClass.hasRail
    ? 0
    : MediaQuery.paddingOf(context).bottom + AppSpaceTokens.s24;

/// AppScreenActions — the actions an `AppScreen` leaves to the end of its
/// content, as Instagram's sign-up and create flows do: nothing is pinned to
/// the bottom. [AppScreenTail] draws them.
class AppScreenActions extends InheritedWidget {
  const AppScreenActions({
    required this.actions,
    required this.onRead,
    required super.child,
    super.key,
  });

  final List<Widget> actions;
  final VoidCallback onRead;

  @override
  bool updateShouldNotify(AppScreenActions oldWidget) =>
      actions != oldWidget.actions;
}

/// AppScreenTail — the last item of a screen's scrolling content: the large
/// call to action and the secondary actions of the `AppScreen` around it,
/// stacked, 20 px from the sides. Draws nothing when the screen has none.
class AppScreenTail extends StatelessWidget {
  const AppScreenTail({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<AppScreenActions>();
    if (scope == null) return const SizedBox.shrink();
    scope.onRead();
    if (scope.actions.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        AppSpaceTokens.s20,
        AppSpaceTokens.s24,
        AppSpaceTokens.s20,
        AppSpaceTokens.s24,
      ),
      child: ButtonTouchTarget(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: AppSpaceTokens.s8,
          children: scope.actions,
        ),
      ),
    );
  }
}

/// AppEndAction — a page's own action (the order row, a button) ending its
/// content, 20 px from the sides and 16 above and below, never pinned. With
/// [maxWidth] it keeps that width, centred.
class AppEndAction extends StatelessWidget {
  const AppEndAction({required this.child, this.maxWidth, super.key});

  final Widget child;
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    final action = Padding(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpaceTokens.s20,
        vertical: AppSpaceTokens.s16,
      ),
      child: ButtonTouchTarget(child: child),
    );
    final width = maxWidth;
    if (width == null) return action;
    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: width),
        child: action,
      ),
    );
  }
}
