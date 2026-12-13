import 'dart:async';
import 'dart:math' as math;

import 'package:apparule/src/core/ui/pressable.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Sheet` `Stop` axis (Measure redesign): where a persistent sheet
/// rests.
enum SheetStop { peek, half, full }

/// What the sheet's owner calls to move it and read where it rests.
class AppStopSheetController extends ChangeNotifier {
  final DraggableScrollableController _sheet = DraggableScrollableController();
  SheetStop _stop = SheetStop.peek;
  _Stops? _stops;

  /// Where the sheet rests, the stop nearest its height.
  SheetStop get stop => _stop;

  /// Moves the sheet to [stop]; a sheet not on screen only records it.
  Future<void> goTo(SheetStop stop, {bool animate = true}) async {
    final stops = _stops;
    if (stops == null || !_sheet.isAttached) return;
    final size = stops.fraction(stop);
    if (animate) {
      await _sheet.animateTo(
        size,
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
      );
    } else {
      _sheet.jumpTo(size);
    }
  }

  /// Peek to half to full and back to peek: the grabber's tap.
  Future<void> cycle({bool animate = true}) => goTo(switch (_stop) {
    SheetStop.peek => SheetStop.half,
    SheetStop.half => SheetStop.full,
    SheetStop.full => SheetStop.peek,
  }, animate: animate);

  void _report(SheetStop stop) {
    if (stop == _stop) return;
    _stop = stop;
    notifyListeners();
  }

  @override
  void dispose() {
    _sheet.dispose();
    super.dispose();
  }
}

class _Stops {
  const _Stops({
    required this.peek,
    required this.half,
    required this.full,
    required this.height,
  });

  final double peek;
  final double half;
  final double full;
  final double height;

  double fraction(SheetStop stop) =>
      switch (stop) {
        SheetStop.peek => peek,
        SheetStop.half => half,
        SheetStop.full => full,
      } /
      height;

  SheetStop nearest(double extent) {
    final px = extent * height;
    var best = SheetStop.peek;
    var distance = double.infinity;
    for (final stop in SheetStop.values) {
      final d = (px - fraction(stop) * height).abs();
      if (d < distance) {
        distance = d;
        best = stop;
      }
    }
    return best;
  }
}

/// AppStopSheet — the Figma `Sheet` set's persistent variant (Measure
/// redesign): a surface with a 40 radius top, a grabber and three stops.
/// It lives over the page (a `Stack` the size of the screen) with nothing
/// dimmed behind it, so the page above stays live. The [header] is pinned
/// under the grabber, [headerHeight] high, with a hairline under it from the
/// half stop up; the [slivers] scroll beneath it, and only at the full stop
/// (a drag at the top of the list lowers the sheet). The end of the list
/// carries the floating tab bar's inset, so the last row rests above the bar
/// while the sheet itself runs behind it.
class AppStopSheet extends StatefulWidget {
  const AppStopSheet({
    required this.controller,
    required this.peekHeight,
    required this.halfHeight,
    required this.fullHeight,
    required this.headerHeight,
    required this.header,
    required this.slivers,
    this.grabberLabel,
    super.key,
  });

  final AppStopSheetController controller;

  /// The visible height at each stop, from the sheet's top edge to the
  /// bottom of the screen.
  final double peekHeight;
  final double halfHeight;
  final double fullHeight;

  /// The pinned header's height, from the sheet's top edge.
  final double headerHeight;
  final Widget Function(BuildContext context, SheetStop stop) header;

  /// The scrolling content under the header, drawn between the header's edge
  /// and the tab bar inset.
  final List<Widget> slivers;

  /// The grabber's accessible name.
  final String? grabberLabel;

  @override
  State<AppStopSheet> createState() => _AppStopSheetState();
}

class _AppStopSheetState extends State<AppStopSheet> {
  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final controller = widget.controller;
    return LayoutBuilder(
      builder: (context, box) {
        final height = box.maxHeight;
        final full = math.min(widget.fullHeight, height);
        final peek = math.min(widget.peekHeight, full - 2);
        final half = widget.halfHeight.clamp(peek + 1, full - 1);
        final stops = _Stops(
          peek: peek,
          half: half,
          full: full,
          height: height,
        );
        controller._stops = stops;
        final corners = BorderRadius.vertical(
          top: Radius.circular(context.appRadii.xxxl),
        );
        final surface = BoxDecoration(
          color: colors.bgSurface,
          borderRadius: corners,
          border: Border(
            top: BorderSide(color: colors.lineHairline),
            left: BorderSide(color: colors.lineHairline),
            right: BorderSide(color: colors.lineHairline),
          ),
        );
        return NotificationListener<DraggableScrollableNotification>(
          onNotification: (notification) {
            controller._report(stops.nearest(notification.extent));
            return false;
          },
          child: DraggableScrollableSheet(
            controller: controller._sheet,
            initialChildSize: stops.fraction(SheetStop.peek),
            minChildSize: stops.fraction(SheetStop.peek),
            maxChildSize: stops.fraction(SheetStop.full),
            snap: true,
            snapSizes: <double>[stops.fraction(SheetStop.half)],
            builder: (context, scroll) => DecoratedBox(
              decoration: surface,
              child: ClipRRect(
                borderRadius: corners,
                child: CustomScrollView(
                  controller: scroll,
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: <Widget>[
                    SliverPersistentHeader(
                      pinned: true,
                      delegate: _Head(
                        height: widget.headerHeight,
                        color: colors.bgSurface,
                        edge: colors.lineHairline,
                        controller: controller,
                        grabber: colors.lineStrong,
                        grabberLabel: widget.grabberLabel,
                        header: widget.header,
                      ),
                    ),
                    ...widget.slivers,
                    SliverToBoxAdapter(
                      child: SizedBox(
                        key: const Key('stop-sheet-inset'),
                        height: tabBarClearance(context),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Head extends SliverPersistentHeaderDelegate {
  const _Head({
    required this.height,
    required this.color,
    required this.edge,
    required this.controller,
    required this.grabber,
    required this.header,
    this.grabberLabel,
  });

  final double height;
  final Color color;
  final Color edge;
  final AppStopSheetController controller;
  final Color grabber;
  final String? grabberLabel;
  final Widget Function(BuildContext context, SheetStop stop) header;

  @override
  double get minExtent => height;

  @override
  double get maxExtent => height;

  @override
  Widget build(
    BuildContext context,
    double shrinkOffset,
    bool overlapsContent,
  ) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final stop = controller.stop;
      return ColoredBox(
        color: color,
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Positioned.fill(child: header(context, stop)),
            PositionedDirectional(
              start: 0,
              end: 0,
              top: 0,
              child: Center(
                child: AppPressable(
                  onPressed: () => unawaited(controller.cycle()),
                  semanticLabel: grabberLabel,
                  excludeSemantics: grabberLabel != null,
                  builder: (context, state) => SizedBox(
                    width: 64,
                    height: 44,
                    child: Align(
                      alignment: Alignment.topCenter,
                      child: Container(
                        width: 36,
                        height: 5,
                        margin: const EdgeInsets.only(top: 7),
                        decoration: BoxDecoration(
                          color: grabber,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (stop != SheetStop.peek)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: SizedBox(height: 1, child: ColoredBox(color: edge)),
              ),
          ],
        ),
      );
    },
  );

  @override
  bool shouldRebuild(_Head oldDelegate) => true;
}
