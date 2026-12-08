import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// Two panes on one surface beside the rail, the iPad frames' list-detail:
/// they start [AdaptiveMetrics.splitStart] from the window's left edge, end
/// [AdaptiveMetrics.splitEndGap] from the right, with a hairline between.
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
    return Padding(
      padding: EdgeInsets.only(
        left: leftInset(context, platform: platform),
        right: AdaptiveMetrics.splitEndGap,
      ),
      child: ColoredBox(
        color: ground ?? colors.bgSurface,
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
                if (divider)
                  ColoredBox(
                    color: colors.lineHairline,
                    child: const SizedBox(width: 1, height: double.infinity),
                  ),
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

/// Whether the window is wide enough for the iPad panes (expanded; a medium
/// window shows one page at a time).
bool hasPanes(BuildContext context) => context.windowClass.isExpanded;
