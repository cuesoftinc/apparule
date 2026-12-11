import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:material_ui/material_ui.dart';

/// [base] with the bottom system inset (home indicator, gesture bar) added,
/// for a scroller that runs to the bottom edge of the screen: its last row
/// stops clear of the inset while the list still scrolls behind it. Inside a
/// pinned-actions page the inset is already consumed and nothing is added.
EdgeInsetsGeometry appScrollPadding(
  BuildContext context,
  EdgeInsetsGeometry base,
) => base.add(EdgeInsets.only(bottom: MediaQuery.paddingOf(context).bottom));

/// The room a centred state leaves at the bottom of a tab screen so it sits in
/// the gap above the floating iOS tab bar: the bar's own height (the body
/// inset `AppShell` extends under it) and the 24 dp the Figma Tab Bar frame
/// keeps above the pill. Zero where the bar docks and shrinks the body
/// (Android) or the side rail replaces it.
double tabBarClearance(BuildContext context) {
  final floating =
      AppPlatform.resolve(context).isIos && !context.windowClass.hasRail;
  return floating
      ? MediaQuery.paddingOf(context).bottom + AppSpaceTokens.s24
      : 0;
}
