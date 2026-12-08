import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:material_ui/material_ui.dart';

/// The one breakpoint system, driven by the window's width (never the device
/// type), so Split View, Slide Over, resizable windows and rotation all land
/// in the right band: under 600 compact, 600 to 839 medium, 840 and up
/// expanded. A window under 480 high (a phone turned sideways) stays compact.
enum WindowClass {
  compact,
  medium,
  expanded;

  static const double mediumMin = 600;
  static const double expandedMin = 840;
  static const double minHeight = 480;

  static WindowClass of(Size size) {
    if (size.height < minHeight) return WindowClass.compact;
    if (size.width >= expandedMin) return WindowClass.expanded;
    if (size.width >= mediumMin) return WindowClass.medium;
    return WindowClass.compact;
  }

  /// A navigation rail replaces the bottom bar from medium up.
  bool get hasRail => this != WindowClass.compact;

  bool get isCompact => this == WindowClass.compact;
  bool get isExpanded => this == WindowClass.expanded;
}

/// The window's real size and class, provided above the router so a screen
/// that lays itself out inside a narrower frame still reads the window.
class WindowInfo extends InheritedWidget {
  const WindowInfo({
    required this.size,
    required super.child,
    this.leftInset = 0,
    super.key,
  });

  final Size size;

  /// The docked Android rail's extra width under a left cutout or bar.
  final double leftInset;

  WindowClass get windowClass => WindowClass.of(size);

  static WindowInfo? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WindowInfo>();

  @override
  bool updateShouldNotify(WindowInfo oldWidget) =>
      size != oldWidget.size || leftInset != oldWidget.leftInset;
}

extension WindowContext on BuildContext {
  /// The page ground: the app's Ground on a phone, and the one white (Surface)
  /// ground the iPad frames draw every page on.
  Color get pageGround {
    final colors = Theme.of(this).extension<AppColors>()!;
    return windowClass.isCompact ? colors.bgGround : colors.bgSurface;
  }

  /// The window size: the provided [WindowInfo], else the media size.
  Size get windowSize =>
      WindowInfo.maybeOf(this)?.size ?? MediaQuery.sizeOf(this);

  WindowClass get windowClass => WindowClass.of(windowSize);
}

/// Content measures from the iPad frames.
abstract final class AdaptiveMetrics {
  /// The iOS side rail: a floating 72 by 408 glass pill, 23 from the left
  /// edge and centred top to bottom, holding seven 58 items 56 apart.
  static const double railWidth = 72;
  static const double railHeight = 408;
  static const double railInset = 23;
  static const double railItem = 58;
  static const double railPitch = 56;

  /// The pill's glass edge (1) plus padding (6) on every side.
  static const double railPadding = 7;

  /// The docked Android rail's width.
  static const double railWidthAndroid = 96;

  /// The rail's right edge: the floating pill (inset plus width), or the
  /// docked Android rail.
  static const double railClearIos = railWidth + railInset;
  static const double railClearAndroid = railWidthAndroid;

  /// The rail's right edge for the platform; the docked Android rail also
  /// covers a left [leftInset] (a cutout or bar in landscape).
  static double railClear({required bool ios, double leftInset = 0}) =>
      ios ? railClearIos : railClearAndroid + leftInset;

  /// The least gap between the rail and any content beside it.
  static const double railGap = 16;

  /// Split panes start a gap after the rail and end this far from the right
  /// edge.
  static const double splitStart = railClearIos + railGap;
  static const double splitEndGap = 16;

  /// The widest a column centred on the whole window can be without going
  /// under the rail.
  static double columnFit(double windowWidth, double clear) =>
      windowWidth - 2 * (clear + railGap);

  /// A centred content column, never under the rail: 468 at 744 growing to
  /// 528 at 834 (two thirds per point), 561 from 840 up.
  static double columnWidth(double windowWidth, double clear) {
    final target = windowWidth >= WindowClass.expandedMin
        ? 561.0
        : (468 + (windowWidth - 744) * 2 / 3).roundToDouble();
    final fit = columnFit(windowWidth, clear);
    return target < fit ? target : fit;
  }

  /// A grid tile's width over its height on the iPad frames (the phone's is
  /// 129.667 by 172).
  static const double tileAspect = 0.88;

  /// A profile grid tile's width over its height: 154.67 by 179 in the
  /// portrait column (and 174.67 by 202 in the 11 inch one), 211 by 222 in
  /// the looks pane beside the header.
  static double profileTileAspect({required bool pane}) =>
      pane ? 211 / 222 : 154.667 / 179;

  /// The profile pane beside the looks (expanded).
  static const double profilePane = 369;

  /// A Discover grid tile's height on the iPad frames: 168 at the 468
  /// column growing a quarter point per column point (183 at 528), and a
  /// 0.86 aspect on the four-column frames (263 at 226.25 wide).
  static double discoverTileHeight(
    double columnWidth,
    WindowClass windowClass,
  ) {
    if (windowClass.isExpanded) {
      final tile = (columnWidth - 3 * 2) / gridColumns(windowClass);
      return (tile / 0.86).roundToDouble();
    }
    return (168 + (columnWidth - 468) / 4).roundToDouble();
  }

  /// Discover's column: the standard column under 840, up to 960 from 840
  /// up.
  static double discoverWidth(
    double windowWidth,
    WindowClass windowClass,
    double clear,
  ) {
    if (!windowClass.isExpanded) return columnWidth(windowWidth, clear);
    final fit = columnFit(windowWidth, clear);
    return fit < 960 ? fit : 960;
  }

  /// Post detail beside its details (expanded): media 579 plus details 420,
  /// from the split start to the room beside the rail.
  static const double postMedia = 579;
  static const double postDetails = 420;
  static double postWidth(
    double windowWidth,
    double clear, {
    double leftInset = 0,
  }) {
    final room = windowWidth - splitStart - leftInset - splitEndGap;
    const full = postMedia + postDetails;
    return room < full ? room : full;
  }

  /// The post frame's left edge: centred on the window, never before the
  /// split start.
  static double postLeft(
    double windowWidth,
    double width, {
    double leftInset = 0,
  }) {
    final centred = (windowWidth - width) / 2;
    final start = splitStart + leftInset;
    return centred < start ? start : centred;
  }

  /// Discover columns: 3 under 840, 4 from 840.
  static int gridColumns(WindowClass windowClass) =>
      windowClass.isExpanded ? 4 : 3;

  /// The outer margin of a whole-screen page (C84): 32 under 840 wide, 40
  /// from 840 up. A page's content reaches this margin on both sides.
  static double pageMargin(double windowWidth) =>
      windowWidth >= WindowClass.expandedMin ? 40 : 32;

  /// The longest line a page's copy runs to inside a layout that fills the
  /// screen.
  static const double readableWidth = 560;

  /// The gap between two columns of one page.
  static const double columnGap = 40;

  /// The pane beside full-height media in a landscape window: 44% of the
  /// width, 460 to 600.
  static double sidePaneWidth(double windowWidth) =>
      (windowWidth * 0.44).clamp(460.0, 600.0).roundToDouble();

  /// The actions column beside the copy under portrait media: 42% of the
  /// content width, 280 to 400.
  static double actionsColumnWidth(double contentWidth) =>
      (contentWidth * 0.42).clamp(280.0, 400.0).roundToDouble();

  /// A window at least as wide as it is high takes the landscape recipes:
  /// media one side, copy and actions the other.
  static bool isLandscape(Size window) => window.width >= window.height;
}
