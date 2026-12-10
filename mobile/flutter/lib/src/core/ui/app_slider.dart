import 'package:apparule/src/core/theme/tokens/radius_tokens.dart';
import 'package:apparule/src/core/ui/app_haptics.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// AppSlider — the Figma `Slider` (284:1969): a designed slider for the ad
/// budget. A 4 px track, an accent fill, a 24 px thumb with a focus ring;
/// every step gives a light haptic tick (SI-7). Arrow keys move one step.
/// [value] and [onChanged] speak steps between [min] and [max].
class AppSlider extends StatefulWidget {
  const AppSlider({
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    required this.semanticLabel,
    this.divisions,
    this.labelFor,
    super.key,
  });

  final double value;
  final double min;
  final double max;

  /// Number of steps; continuous when null.
  final int? divisions;
  final ValueChanged<double>? onChanged;
  final String semanticLabel;

  /// Spoken value for a position, such as the formatted budget; the whole
  /// number when null.
  final String Function(double value)? labelFor;

  @override
  State<AppSlider> createState() => _AppSliderState();
}

class _AppSliderState extends State<AppSlider> {
  bool _focused = false;
  bool _dragging = false;
  double? _lastStep;

  double _snap(double raw) {
    final clamped = raw.clamp(widget.min, widget.max);
    final steps = widget.divisions;
    if (steps == null) return clamped;
    final unit = (widget.max - widget.min) / steps;
    return widget.min + (((clamped - widget.min) / unit).round() * unit);
  }

  void _emit(double next) {
    if (widget.onChanged == null) return;
    if (_lastStep != next) {
      AppHaptics.light();
      _lastStep = next;
    }
    widget.onChanged!(next);
  }

  double get _step => widget.divisions == null
      ? (widget.max - widget.min) / 20
      : (widget.max - widget.min) / widget.divisions!;

  String _say(double v) => widget.labelFor?.call(v) ?? v.toStringAsFixed(0);

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final enabled = widget.onChanged != null;
    final fraction = widget.max == widget.min
        ? 0.0
        : ((widget.value - widget.min) / (widget.max - widget.min)).clamp(
            0.0,
            1.0,
          );
    return Semantics(
      slider: true,
      label: widget.semanticLabel,
      value: _say(widget.value),
      increasedValue: _say(_snap(widget.value + _step)),
      decreasedValue: _say(_snap(widget.value - _step)),
      enabled: enabled,
      onIncrease: enabled ? () => _emit(_snap(widget.value + _step)) : null,
      onDecrease: enabled ? () => _emit(_snap(widget.value - _step)) : null,
      child: Focus(
        canRequestFocus: enabled,
        onFocusChange: (v) => setState(() => _focused = v),
        onKeyEvent: (node, event) {
          if (event is! KeyDownEvent || !enabled) return KeyEventResult.ignored;
          final step = _step;
          if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
            _emit(_snap(widget.value + step));
            return KeyEventResult.handled;
          }
          if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
            _emit(_snap(widget.value - step));
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: MouseRegion(
          cursor: enabled
              ? SystemMouseCursors.click
              : SystemMouseCursors.forbidden,
          child: LayoutBuilder(
            builder: (context, box) {
              final width = box.maxWidth - 24;
              void update(double dx) => _emit(
                _snap(
                  widget.min + (dx - 12) / width * (widget.max - widget.min),
                ),
              );
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTapDown: enabled ? (d) => update(d.localPosition.dx) : null,
                onHorizontalDragStart: enabled
                    ? (_) => setState(() => _dragging = true)
                    : null,
                onHorizontalDragUpdate: enabled
                    ? (d) => update(d.localPosition.dx)
                    : null,
                onHorizontalDragEnd: (_) => setState(() => _dragging = false),
                child: Opacity(
                  opacity: enabled ? 1 : 0.4,
                  child: SizedBox(
                    height: 44,
                    child: Stack(
                      alignment: AlignmentDirectional.centerStart,
                      children: <Widget>[
                        Positioned(
                          left: 12,
                          right: 12,
                          child: Container(
                            height: 4,
                            decoration: BoxDecoration(
                              color: colors.lineHairline,
                              borderRadius: BorderRadius.circular(
                                AppRadiusTokens.full,
                              ),
                            ),
                          ),
                        ),
                        PositionedDirectional(
                          start: 12,
                          width: width * fraction,
                          child: Container(
                            height: 4,
                            decoration: BoxDecoration(
                              color: colors.accentDefault,
                              borderRadius: BorderRadius.circular(
                                AppRadiusTokens.full,
                              ),
                            ),
                          ),
                        ),
                        PositionedDirectional(
                          start: width * fraction,
                          child: Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: colors.accentDefault,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: colors.bgSurface,
                                width: 3,
                              ),
                              boxShadow: <BoxShadow>[
                                BoxShadow(
                                  color: colors.overlayShadow,
                                  blurRadius: _dragging ? 10 : 4,
                                  offset: const Offset(0, 2),
                                ),
                                if (_focused)
                                  BoxShadow(
                                    color: colors.focusRing,
                                    spreadRadius: 2,
                                  ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
