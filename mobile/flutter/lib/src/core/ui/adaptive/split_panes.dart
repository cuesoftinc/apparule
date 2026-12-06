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
    this.platform,
    this.divider = true,
    super.key,
  });

  final Widget primary;
  final Widget secondary;
  final double Function(double width) primaryWidth;
  final AppPlatform? platform;

  /// Whether a hairline separates the panes.
  final bool divider;

  /// The left inset that puts the panes at [AdaptiveMetrics.splitStart].
  static double leftInset(BuildContext context, {AppPlatform? platform}) {
    final ios = AppPlatform.resolve(context, platform).isIos;
    return AdaptiveMetrics.splitStart - AdaptiveMetrics.railClear(ios: ios);
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return ColoredBox(
      color: colors.bgSurface,
      child: Padding(
        padding: EdgeInsets.only(
          left: leftInset(context, platform: platform),
          right: AdaptiveMetrics.splitEndGap,
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final line = divider ? 1.0 : 0.0;
            final width = primaryWidth(constraints.maxWidth);
            final inner = MediaQuery.of(context);
            return Row(
              children: <Widget>[
                SizedBox(
                  width: width,
                  child: MediaQuery(
                    data: inner.copyWith(size: Size(width, inner.size.height)),
                    child: primary,
                  ),
                ),
                if (divider)
                  ColoredBox(
                    color: colors.lineHairline,
                    child: SizedBox(width: line, height: double.infinity),
                  ),
                Expanded(
                  child: MediaQuery(
                    data: inner.copyWith(
                      size: Size(
                        constraints.maxWidth - width - line,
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
