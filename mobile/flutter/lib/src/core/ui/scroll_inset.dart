import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:material_ui/material_ui.dart';

/// AppScreenInset — the room an `AppScreen` header floating over its body
/// takes at the top of the body, for the scrollers inside it. Zero while the
/// header is docked above the body.
class AppScreenInset extends InheritedWidget {
  const AppScreenInset({required this.top, required super.child, super.key});

  final double top;

  static double topOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AppScreenInset>()?.top ?? 0;

  @override
  bool updateShouldNotify(AppScreenInset oldWidget) => top != oldWidget.top;
}

/// [base] with the bottom system inset (home indicator, gesture bar, or the
/// floating bar and its gap, which `FloatingBarHost` adds to it) and the top
/// inset of an `AppScreen` header floating over the body added, for a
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
