import 'dart:math' as math;

import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/value_pill.dart';
import 'package:apparule/src/features/measurements/presentation/measure_marks.dart';
import 'package:material_ui/material_ui.dart';

/// What the body draws for one measurement that has a ring.
typedef RingEntry = ({String name, String label, String value});

/// The rings on the body (Figma `Ring`, `Ring End` and `Value Pill`): the
/// bust (or chest), waist and hip drawn faint across the figure; the
/// [selected] one drawn in the accent, thicker, with a dot on its end and its
/// value pill. [allPills] puts a pill on every ring end (the iPad body).
/// Tapping a ring or its pill calls [onSelect].
///
/// It fills the view the body stands in, centred on the figure: the fractions
/// of [kRingMarks] are of its height. A pill sits right of its ring end and
/// never crosses the view's edge: where it would, it sits left of the ring,
/// or above it where neither side has room.
class MeasureRings extends StatelessWidget {
  const MeasureRings({
    required this.entries,
    required this.selected,
    required this.onSelect,
    this.allPills = false,
    this.figureAspect,
    super.key,
  });

  /// The measurements that have a ring, by name.
  final List<RingEntry> entries;
  final String? selected;
  final ValueChanged<String> onSelect;
  final bool allPills;

  /// The tallest the figure stands against its width (height over width),
  /// for a view that frames the body to fit it (the 3D stage): in a view
  /// narrower than that the body is smaller than the view and centred in it,
  /// and the rings follow it. Null where the figure fills the view's height.
  final double? figureAspect;

  static const double _hit = 28;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return LayoutBuilder(
      builder: (context, box) {
        final view = box.maxHeight;
        final aspect = figureAspect;
        // The figure's own height and where it starts: the marks are
        // fractions of it, not of a view taller than it stands.
        final height = aspect == null
            ? view
            : math.min(view, box.maxWidth * aspect);
        final top = (view - height) / 2;
        final centre = box.maxWidth / 2;
        final children = <Widget>[];
        for (final entry in entries) {
          final mark = kRingMarks[entry.name];
          if (mark == null) continue;
          final on = entry.name == selected;
          final key = kKeyRings.contains(entry.name);
          if (!on && !key) continue;
          final y = top + mark.y * height;
          final width = mark.width * height;
          final thickness = on ? 3.0 : 2.0;
          final left = centre - width / 2;
          children.add(
            Positioned(
              left: left,
              top: y - _hit / 2 + thickness / 2,
              width: width,
              height: _hit,
              child: Semantics(
                button: true,
                selected: on,
                label: '${entry.label} ${entry.value}',
                excludeSemantics: true,
                onTap: () => onSelect(entry.name),
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onSelect(entry.name),
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: Center(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: on
                              ? colors.accentDefault
                              : colors.accentDefault.withValues(alpha: 0.7),
                          borderRadius: BorderRadius.circular(2),
                        ),
                        child: SizedBox(width: width, height: thickness),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          if (on || allPills) {
            final end = left + width;
            if (on) {
              children.add(
                Positioned(
                  left: end - 4,
                  top: y + thickness / 2 - 4,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.accentDefault,
                        shape: BoxShape.circle,
                      ),
                      child: const SizedBox(width: 8, height: 8),
                    ),
                  ),
                ),
              );
            } else {
              children.add(
                Positioned(
                  left: end - 4,
                  top: y + thickness / 2 - 4,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: colors.accentDefault.withValues(alpha: 0.7),
                        shape: BoxShape.circle,
                      ),
                      child: const SizedBox(width: 8, height: 8),
                    ),
                  ),
                ),
              );
            }
            children.add(
              Positioned.fill(
                child: CustomSingleChildLayout(
                  delegate: _PillPlacement(
                    ringLeft: left,
                    ringRight: end,
                    centreY: y + thickness / 2,
                  ),
                  child: AppValuePill(
                    label: entry.label,
                    value: entry.value,
                    selected: on,
                    onPressed: () => onSelect(entry.name),
                  ),
                ),
              ),
            );
          }
        }
        return Stack(clipBehavior: Clip.none, children: children);
      },
    );
  }
}

/// A value pill beside its ring: right of the ring end, else left of the
/// ring, else just above it; inside the view and clear of the ring always.
class _PillPlacement extends SingleChildLayoutDelegate {
  const _PillPlacement({
    required this.ringLeft,
    required this.ringRight,
    required this.centreY,
  });

  static const double _gap = 8;

  final double ringLeft;
  final double ringRight;
  final double centreY;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final right = ringRight + _gap;
    if (right + childSize.width <= size.width) {
      return Offset(right, centreY - childSize.height / 2);
    }
    final left = ringLeft - _gap - childSize.width;
    if (left >= 0) return Offset(left, centreY - childSize.height / 2);
    // A tall, narrow view (the iPad's panel) leaves no room beside a wide
    // ring: the pill stands just above it, centred, inside the view.
    final centred = (ringLeft + ringRight - childSize.width) / 2;
    return Offset(
      centred.clamp(0, math.max(0, size.width - childSize.width)).toDouble(),
      centreY - _gap / 2 - childSize.height,
    );
  }

  @override
  bool shouldRelayout(_PillPlacement oldDelegate) =>
      ringLeft != oldDelegate.ringLeft ||
      ringRight != oldDelegate.ringRight ||
      centreY != oldDelegate.centreY;
}
