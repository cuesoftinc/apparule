import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

/// A feed video plays once this share of it shows ("mostly visible"), and
/// pauses below it.
const double feedVideoPlaysFrom = 0.5;

/// VisibleFraction — builds its child with how much of it shows inside the
/// nearest scrollable's viewport (0 to 1), re-measured on every scroll and
/// after every layout. A feed card uses it to start its video when most of
/// it is on screen. It also tells what it builds how much of the card's
/// bottom lies under the bars over the list's lower edge (the floating tab
/// bar, the home indicator): [coveredBottomOf], so the card keeps its
/// controls where they can be seen and tapped.
class VisibleFraction extends StatefulWidget {
  const VisibleFraction({required this.builder, super.key});

  final Widget Function(BuildContext context, double fraction) builder;

  /// How much of the nearest [VisibleFraction] card's bottom is under the
  /// bottom bars, in logical pixels; 0 outside one.
  static double coveredBottomOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_CoveredBottom>()?.value ?? 0;

  @override
  State<VisibleFraction> createState() => _VisibleFractionState();
}

class _VisibleFractionState extends State<VisibleFraction> {
  ScrollPosition? _position;
  double _fraction = 0;
  double _covered = 0;
  bool _queued = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final position = Scrollable.maybeOf(context)?.position;
    if (position != _position) {
      _position?.removeListener(_measureAfterFrame);
      _position = position?..addListener(_measureAfterFrame);
    }
  }

  @override
  void dispose() {
    _position?.removeListener(_measureAfterFrame);
    super.dispose();
  }

  /// A scroll moves the content before the frame that lays it out, so the
  /// card is measured once that frame is done.
  void _measureAfterFrame() {
    if (_queued || !mounted) return;
    _queued = true;
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      _measure();
    });
  }

  void _measure() {
    if (!mounted) return;
    final box = context.findRenderObject();
    final viewport = Scrollable.maybeOf(context)?.context.findRenderObject();
    if (box is! RenderBox ||
        viewport is! RenderBox ||
        !box.attached ||
        !viewport.attached ||
        !box.hasSize ||
        !viewport.hasSize ||
        box.size.height <= 0) {
      return;
    }
    final top = box.localToGlobal(Offset.zero).dy;
    final view = viewport.localToGlobal(Offset.zero).dy;
    final shown =
        (top + box.size.height).clamp(view, view + viewport.size.height) -
        top.clamp(view, view + viewport.size.height);
    final fraction = (shown / box.size.height).clamp(0.0, 1.0);
    // The list runs under the bars at its foot; its own context still has
    // their height as bottom padding (the card's may have had it removed).
    final scrollable = Scrollable.maybeOf(context)!.context;
    final clear =
        view + viewport.size.height - MediaQuery.paddingOf(scrollable).bottom;
    final covered = (top + box.size.height - clear).clamp(
      0.0,
      box.size.height,
    );
    if ((fraction - _fraction).abs() < 0.02 && (covered - _covered).abs() < 1) {
      return;
    }
    setState(() {
      _fraction = fraction;
      _covered = covered;
    });
  }

  @override
  Widget build(BuildContext context) {
    _measureAfterFrame();
    return _CoveredBottom(
      value: _covered,
      child: Builder(builder: (context) => widget.builder(context, _fraction)),
    );
  }
}

class _CoveredBottom extends InheritedWidget {
  const _CoveredBottom({required this.value, required super.child});

  final double value;

  @override
  bool updateShouldNotify(_CoveredBottom oldWidget) => value != oldWidget.value;
}
