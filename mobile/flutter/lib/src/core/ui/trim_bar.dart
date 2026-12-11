import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/radius_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// TrimBar — the Figma `Trim Bar`: a 56 px filmstrip with two drag handles
/// that choose the part of the clip to keep (3 s up to the 20 s Reel limit),
/// the parts outside the window dimmed, and a row under it with the start,
/// the kept length and the end. [start] and [end] are fractions of the clip
/// (0 to 1); [onChanged] reports new fractions; [clip] is the clip's length.
class TrimBar extends StatelessWidget {
  const TrimBar({
    required this.start,
    required this.end,
    required this.clip,
    required this.onChanged,
    this.frames = const <ImageProvider<Object>?>[null, null, null, null, null],
    this.startText,
    this.endText,
    this.keptText,
    this.startHandleLabel,
    this.endHandleLabel,
    super.key,
  });

  final double start;
  final double end;
  final Duration clip;
  final void Function(double start, double end) onChanged;
  final List<ImageProvider<Object>?> frames;

  /// The words of the row under the strip and of the two handles.
  final String Function(String time)? startText;
  final String Function(String time)? endText;
  final String Function(int seconds)? keptText;
  final String? startHandleLabel;
  final String? endHandleLabel;

  static const double _handle = 44;
  static const double _stripHeight = 56;
  static const double _minGap = 3000;

  static String clock(Duration d) {
    final s = d.inSeconds;
    return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    final type = context.appType;
    final startAt = Duration(
      milliseconds: (clip.inMilliseconds * start).round(),
    );
    final endAt = Duration(milliseconds: (clip.inMilliseconds * end).round());
    final kept = ((endAt - startAt).inMilliseconds / 1000).round();
    final minFraction = clip.inMilliseconds == 0
        ? 0.05
        : (_minGap / clip.inMilliseconds).clamp(0.05, 0.5);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        SizedBox(
          height: _stripHeight,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(context.appRadii.md),
            child: LayoutBuilder(
              builder: (context, box) {
                final width = box.maxWidth;
                final left = start * width;
                final right = end * width;
                return Stack(
                  clipBehavior: Clip.none,
                  children: <Widget>[
                    Positioned.fill(
                      child: Row(
                        children: <Widget>[
                          for (final frame in frames)
                            Expanded(child: AppPhoto(image: frame)),
                        ],
                      ),
                    ),
                    PositionedDirectional(
                      start: 0,
                      width: left,
                      top: 0,
                      bottom: 0,
                      child: ColoredBox(color: colors.overlayScrim),
                    ),
                    PositionedDirectional(
                      start: right,
                      end: 0,
                      top: 0,
                      bottom: 0,
                      child: ColoredBox(color: colors.overlayScrim),
                    ),
                    PositionedDirectional(
                      start: left,
                      width: right - left,
                      top: 0,
                      bottom: 0,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            border: Border.symmetric(
                              horizontal: BorderSide(
                                color: colors.accentDefault,
                                width: AppSpaceTokens.s2,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                    _Handle(
                      left: left,
                      semanticLabel:
                          startHandleLabel ?? context.l10n.reelTrimStartLabel,
                      leading: true,
                      onDrag: (dx) => onChanged(
                        (start + dx / width).clamp(0.0, end - minFraction),
                        end,
                      ),
                    ),
                    _Handle(
                      left: right - _handle,
                      semanticLabel:
                          endHandleLabel ?? context.l10n.reelTrimEndLabel,
                      leading: false,
                      onDrag: (dx) => onChanged(
                        start,
                        (end + dx / width).clamp(start + minFraction, 1.0),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
        const SizedBox(height: AppSpaceTokens.s8),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: <Widget>[
            Flexible(
              child: Text(
                (startText ?? context.l10n.reelTrimStart)(clock(startAt)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.caption.copyWith(color: colors.textSecondary),
              ),
            ),
            Flexible(
              child: Text(
                (keptText ?? context.l10n.reelTrimSelected)(kept),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.label.copyWith(color: colors.accentText),
              ),
            ),
            Flexible(
              child: Text(
                (endText ?? context.l10n.reelTrimEnd)(clock(endAt)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: type.caption.copyWith(color: colors.textSecondary),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// A 44 wide touch target inside the window's edge with the 8 wide accent
/// grip and its chevron.
class _Handle extends StatelessWidget {
  const _Handle({
    required this.left,
    required this.onDrag,
    required this.semanticLabel,
    required this.leading,
  });

  final double left;
  final ValueChanged<double> onDrag;
  final String semanticLabel;
  final bool leading;

  @override
  Widget build(BuildContext context) {
    final colors = context.appColors;
    return PositionedDirectional(
      start: left,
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
            child: Align(
              alignment: leading
                  ? AlignmentDirectional.centerStart
                  : AlignmentDirectional.centerEnd,
              child: Container(
                width: 8,
                decoration: BoxDecoration(
                  color: colors.accentDefault,
                  borderRadius: BorderRadius.circular(AppRadiusTokens.xs),
                ),
                child: Center(
                  child: Icon(
                    leading ? AppIcons.chevronLeft : AppIcons.chevronRight,
                    size: 8,
                    color: colors.textOnAccent,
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
