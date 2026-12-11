import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_divider.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// Two panes on one surface beside the rail, the iPad frames' list-detail:
/// they start [AdaptiveMetrics.splitStart] from the window's left edge, end
/// [AdaptiveMetrics.splitEndGap] from the right, with a hairline between.
/// The ground runs under the insets too, so the page fills the region with
/// no strip of another ground at either side (C84).
/// [primaryWidth] gets the width of the pair and returns the primary pane's.
class SplitPanes extends StatelessWidget {
  const SplitPanes({
    required this.primary,
    required this.secondary,
    required this.primaryWidth,
    this.divider = true,
    this.ground,
    this.platform,
    super.key,
  });

  final Widget primary;
  final Widget secondary;
  final double Function(double width) primaryWidth;

  /// The hairline between the panes; the profile frames draw none.
  final bool divider;

  /// The ground under the panes: the Surface unless a frame draws the Ground.
  final Color? ground;
  final AppPlatform? platform;

  /// The left inset that puts the panes at [AdaptiveMetrics.splitStart].
  static double leftInset(BuildContext context, {AppPlatform? platform}) {
    final ios = AppPlatform.resolve(context, platform).isIos;
    return AdaptiveMetrics.splitStart - AdaptiveMetrics.railClear(ios: ios);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return ColoredBox(
      color: ground ?? colors.bgSurface,
      child: Padding(
        padding: EdgeInsetsDirectional.only(
          start: leftInset(context, platform: platform),
          end: AdaptiveMetrics.splitEndGap,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final width = primaryWidth(constraints.maxWidth);
            final inner = MediaQuery.of(context);
            return Row(
              children: <Widget>[
                SizedBox(
                  width: width,
                  child: MediaQuery(
                    data: inner.copyWith(size: Size(width, inner.size.height)),
                    // Its own messenger: a toast shows once, not in both
                    // panes' scaffolds (a messenger draws it in each).
                    child: ScaffoldMessenger(child: primary),
                  ),
                ),
                if (divider) const AppDivider(vertical: true),
                Expanded(
                  child: MediaQuery(
                    data: inner.copyWith(
                      size: Size(
                        constraints.maxWidth - width - (divider ? 1 : 0),
                        inner.size.height,
                      ),
                    ),
                    child: secondary,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// The width the two panes share in a window [windowWidth] wide: the room
/// right of the split start, less the end gap and a docked rail's
/// [leftInset].
double panesWidth(double windowWidth, {double leftInset = 0}) =>
    windowWidth -
    AdaptiveMetrics.splitStart -
    AdaptiveMetrics.splitEndGap -
    leftInset;

/// The widest a list pane gets beside its detail: the one width the Messages
/// inbox and the Notifications list share.
const double kListPaneMax = 360;

/// The narrowest a list pane or a detail pane gets beside the other.
const double kPaneMin = 300;

/// Whether the window holds a list beside its detail: an expanded window
/// (840 and up) with room for two [kPaneMin] panes, in any orientation. A
/// medium window, portrait included, shows one page at a time with Back, in
/// one centred column.
bool hasPanes(BuildContext context) {
  if (!context.windowClass.isExpanded) return false;
  final leftInset = WindowInfo.maybeOf(context)?.leftInset ?? 0;
  return panesWidth(context.windowSize.width, leftInset: leftInset) >=
      2 * kPaneMin;
}

/// A list pane's width: [share] of the pair, never under [kPaneMin] nor
/// over [max].
double listPaneWidth(
  double width, {
  double share = 1 / 3,
  double max = double.infinity,
}) {
  final want = (width * share).roundToDouble();
  final capped = want > max ? max : want;
  return capped < kPaneMin ? kPaneMin : capped;
}
