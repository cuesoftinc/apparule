import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A page's media above its content inside a scroll view (C84): the media
/// takes every row of the [viewport] the content leaves, never less than
/// [minMedia], so a short page has no empty lower half and a long one
/// scrolls under a media band of [minMedia].
///
/// The content is laid out at its own height (no flexible children).
class MediaFillColumn extends MultiChildRenderObjectWidget {
  MediaFillColumn({
    required Widget media,
    required Widget content,
    required this.viewport,
    required this.minMedia,
    super.key,
  }) : super(children: <Widget>[media, content]);

  /// The height of the scroll view the column sits in.
  final double viewport;

  /// The least height the media keeps.
  final double minMedia;

  @override
  RenderMediaFill createRenderObject(BuildContext context) =>
      RenderMediaFill(viewport, minMedia);

  @override
  void updateRenderObject(BuildContext context, RenderMediaFill renderObject) {
    renderObject
      ..viewport = viewport
      ..minMedia = minMedia;
  }
}

/// The render box of [MediaFillColumn].
class RenderMediaFill extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _FillParentData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _FillParentData> {
  /// A column whose media fills a [viewport] tall scroll view, at least
  /// [minMedia] high.
  RenderMediaFill(this._viewport, this._minMedia);

  /// The height of the scroll view the column sits in.
  double get viewport => _viewport;
  double _viewport;
  set viewport(double value) {
    if (value == _viewport) return;
    _viewport = value;
    markNeedsLayout();
  }

  /// The least height the media keeps.
  double get minMedia => _minMedia;
  double _minMedia;
  set minMedia(double value) {
    if (value == _minMedia) return;
    _minMedia = value;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _FillParentData) {
      child.parentData = _FillParentData();
    }
  }

  @override
  void performLayout() {
    final width = constraints.maxWidth;
    final media = firstChild!;
    final content = childAfter(media)!
      ..layout(BoxConstraints.tightFor(width: width), parentUsesSize: true);
    final mediaHeight = math.max(
      _minMedia,
      _viewport - content.size.height,
    );
    media.layout(
      BoxConstraints.tightFor(width: width, height: mediaHeight),
    );
    (content.parentData! as _FillParentData).offset = Offset(0, mediaHeight);
    size = constraints.constrain(
      Size(width, mediaHeight + content.size.height),
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}

class _FillParentData extends ContainerBoxParentData<RenderBox> {}
