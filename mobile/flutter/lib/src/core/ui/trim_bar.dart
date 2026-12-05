import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// TrimBar — the Figma `Trim Bar` (277:1167): a filmstrip with two drag
/// handles that choose the part of the clip to keep, between 3 s and the
/// 90 s Reel limit. [start] and [end] are fractions of the clip (0 to 1);
/// [onChanged] reports new fractions. The strip is the frames' stand-ins.
class TrimBar extends StatelessWidget {
  const TrimBar({
    required this.start,
    required this.end,
    required this.onChanged,
    this.durationLabel,
    this.frames = const <ImageProvider<Object>?>[null, null, null, null, null],
    super.key,
  });

  final double start;
  final double end;
  final void Function(double start, double end) onChanged;

  /// The kept length, such as `0:24`.
  final String? durationLabel;
  final List<ImageProvider<Object>?> frames;

  static const double _handle = 16;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return SizedBox(
      height: 80,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          if (durationLabel != null)
            Align(
              alignment: Alignment.centerRight,
              child: Text(
                durationLabel!,
                style: context.appType.count.copyWith(
                  color: colors.textSecondary,
                ),
              ),
            ),
          const SizedBox(height: 4),
          SizedBox(
            height: 48,
            child: LayoutBuilder(
              builder: (context, box) {
                final width = box.maxWidth;
                final left = start * (width - 2 * _handle);
                final right = end * (width - 2 * _handle) + _handle;
                return Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    Positioned.fill(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: _handle,
                        ),
                        child: Row(
                          children: <Widget>[
                            for (final frame in frames)
                              Expanded(child: AppPhoto(image: frame)),
                          ],
                        ),
                      ),
                    ),
                    Positioned(
                      left: left,
                      width: right - left + _handle,
                      top: 0,
                      bottom: 0,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.symmetric(
                              horizontal: BorderSide(
                                color: colors.accentDefault,
                                width: 2,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    _Handle(
                      left: left,
                      semanticLabel: 'Trim start',
                      onDrag: (dx) {
                        final next = (start + dx / (width - 2 * _handle)).clamp(
                          0.0,
                          end - 0.05,
                        );
                        onChanged(next, end);
                      },
                    ),
                    _Handle(
                      left: right,
                      semanticLabel: 'Trim end',
                      onDrag: (dx) {
                        final next = (end + dx / (width - 2 * _handle)).clamp(
                          start + 0.05,
                          1.0,
                        );
                        onChanged(start, next);
                      },
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _Handle extends StatelessWidget {
  const _Handle({
    required this.left,
    required this.onDrag,
    required this.semanticLabel,
  });

  final double left;
  final ValueChanged<double> onDrag;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return Positioned(
      left: left,
      top: 0,
      bottom: 0,
      width: TrimBar._handle,
      child: Semantics(
        label: semanticLabel,
        slider: true,
        child: MouseRegion(
          cursor: SystemMouseCursors.resizeLeftRight,
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onHorizontalDragUpdate: (d) => onDrag(d.delta.dx),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: colors.accentDefault,
                borderRadius: BorderRadius.circular(context.appRadii.xs),
              ),
              child: Center(
                child: Container(
                  width: 2,
                  height: 16,
                  decoration: BoxDecoration(
                    color: colors.textOnAccent,
                    borderRadius: BorderRadius.circular(1),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
