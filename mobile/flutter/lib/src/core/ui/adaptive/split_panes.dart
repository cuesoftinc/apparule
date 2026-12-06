import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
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
    super.key,
  });

  final Widget primary;
  final Widget secondary;
  final double Function(double width) primaryWidth;
  final AppPlatform? platform;

  /// The left inset that puts the panes at [AdaptiveMetrics.splitStart].
  static double leftInset(BuildContext context, {AppPlatform? platform}) {
    final ios = AppPlatform.resolve(context, platform).isIos;
    final clear = ios
        ? AdaptiveMetrics.railClearIos
        : AdaptiveMetrics.railClearAndroid;
    return AdaptiveMetrics.splitStart - clear;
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
        color: colors.bgSurface,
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
                    child: primary,
                  ),
                ),
                ColoredBox(
                  color: colors.lineHairline,
                  child: const SizedBox(width: 1, height: double.infinity),
                ),
                Expanded(
                  child: MediaQuery(
                    data: inner.copyWith(
                      size: Size(
                        constraints.maxWidth - width - 1,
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

/// Whether the window is wide enough for the iPad panes (medium and up).
bool hasPanes(BuildContext context) => context.windowClass.hasRail;
