import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/stop_sheet.dart';
import 'package:material_ui/material_ui.dart';

/// Where the phone Measure screen puts its parts (Figma Measure redesign,
/// 393 by 852): the top row 2 below the status bar, the body stage under it,
/// the Front, Side and Back row at the foot of the stage, and a sheet that
/// rests at three heights over the page.
class MeasurePhoneGeometry {
  MeasurePhoneGeometry(BuildContext context, this.height)
    : top = MediaQuery.paddingOf(context).top + 2,
      clearance = tabBarClearance(context);

  /// The screen's height, under the tab bar.
  final double height;

  /// The top row's top edge.
  final double top;

  /// The tab bar's own room at the foot, which the sheet runs behind.
  final double clearance;

  static const double bar = 44;

  /// The view row's height and its gap above the sheet.
  static const double viewRow = 44;
  static const double viewGap = 10;

  /// The sheet's visible height at the peek stop: 145 above the tab bar.
  double get peekHeight => 145 + clearance;
  double get halfHeight => peekHeight + 202;
  double get fullHeight => height - (top + bar + 8);

  /// The pinned header: grabber and title, then the key figures or filters.
  static const double headerHeight = 122;

  double sheetFor(SheetStop stop) => switch (stop) {
    SheetStop.peek => peekHeight,
    SheetStop.half => halfHeight,
    SheetStop.full => fullHeight,
  };

  /// The stage's top edge, under the top row.
  double get stageTop => top + bar;

  /// The stage's height above the view row at [stop]; the full stop keeps
  /// the half stop's, as the sheet covers it.
  double stageHeight(SheetStop stop) {
    final sheet = sheetFor(stop == SheetStop.full ? SheetStop.half : stop);
    return (height - sheet - viewGap - viewRow - stageTop).clamp(
      120.0,
      double.infinity,
    );
  }
}

/// The room round the iPad layouts inside the region beside the rail (Figma
/// iPad Portrait 744): 10 from the rail's clear edge, 16 at the right, 12
/// under the pane.
const EdgeInsets kMeasureWideInsets = EdgeInsets.fromLTRB(10, 0, 16, 12);
