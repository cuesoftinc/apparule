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
  const WindowInfo({required this.size, required super.child, super.key});

  final Size size;

  WindowClass get windowClass => WindowClass.of(size);

  static WindowInfo? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WindowInfo>();

  @override
  bool updateShouldNotify(WindowInfo oldWidget) => size != oldWidget.size;
}

extension WindowContext on BuildContext {
  /// The window size: the provided [WindowInfo], else the media size.
  Size get windowSize =>
      WindowInfo.maybeOf(this)?.size ?? MediaQuery.sizeOf(this);

  WindowClass get windowClass => WindowClass.of(windowSize);
}

/// Content measures from the iPad frames.
abstract final class AdaptiveMetrics {
  /// The side rail's width and its inset from the window's left edge.
  static const double railWidth = 96;
  static const double railInset = 12;

  /// Content starts this far from the left once the rail is drawn: the
  /// floating glass rail (inset plus width), or the docked Android rail.
  static const double railClearIos = railWidth + railInset;
  static const double railClearAndroid = railWidth;

  /// Split panes start a further gap after the rail and end this far from
  /// the right edge.
  static const double splitStart = 120;
  static const double splitEndGap = 16;

  /// A centred content column: 520 under an 800 window, 560 from 800 up,
  /// never wider than [available].
  static double columnWidth(double windowWidth, double available) {
    final width = windowWidth >= 800 ? 560.0 : 520.0;
    return width < available ? width : available;
  }

  /// A grid tile's width over its height on the iPad frames (the phone's is
  /// 129.667 by 172).
  static const double tileAspect = 0.88;

  /// Discover's column: 584 under an 840 window, 960 from 840 up.
  static double discoverWidth(WindowClass windowClass) =>
      windowClass.isExpanded ? 960 : 584;

  /// Post detail beside its details (expanded): media 560 plus details 420.
  static const double postWidth = 980;

  /// Discover columns: 3 under 840, 4 from 840.
  static int gridColumns(WindowClass windowClass) =>
      windowClass.isExpanded ? 4 : 3;
}
