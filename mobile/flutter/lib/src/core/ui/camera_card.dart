import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:material_ui/material_ui.dart';

/// Where the camera sits in the window on a medium or expanded window
/// (C84): the 9:16 viewfinder card (the story's and the Reel's own shape)
/// as tall as the window allows, and the controls laid out around it for
/// the width, never a phone screen with blank bands either side.
///
/// Portrait: the close and the tools stand in a column at the left margin,
/// the gallery, the modes over the shutter and the flip in a row under the
/// card from margin to margin. Landscape: the close and the tools at the
/// left margin, the modes, gallery, shutter and flip in a column at the
/// right margin, as the iPad camera does.
@immutable
class CameraWindowLayout {
  const CameraWindowLayout._({
    required this.window,
    required this.card,
    required this.margin,
    required this.landscape,
    required this.top,
    required this.bottom,
  });

  factory CameraWindowLayout.of(Size window, EdgeInsets padding) {
    final margin = AdaptiveMetrics.pageMargin(window.width);
    final landscape = AdaptiveMetrics.isLandscape(window);
    final top = padding.top + AppSpaceTokens.s16;
    final bottom = math.max(padding.bottom, AppSpaceTokens.s24);
    // The room under the card in portrait: the modes, their gap, the
    // shutter row and the gap above them.
    final below = landscape ? 0.0 : modesHeight + 12 + shutterRow + 16;
    final maxH = window.height - top - bottom - below;
    final side = landscape ? rightColumn : sideColumn;
    final maxW = window.width - 2 * (margin + side + AppSpaceTokens.s16);
    var h = math.max(0, maxH).toDouble();
    var w = h * 9 / 16;
    if (w > maxW) {
      w = math.max(0, maxW).toDouble();
      h = w * 16 / 9;
    }
    final left = (window.width - w) / 2;
    final cardTop = top + (maxH - h) / 2;
    return CameraWindowLayout._(
      window: window,
      card: Rect.fromLTWH(left, cardTop, w, h),
      margin: margin,
      landscape: landscape,
      top: top,
      bottom: bottom,
    );
  }

  /// The viewfinder card's corners.
  static const double radius = 20;

  /// The viewfinder card's box (layout tests find it by this).
  static const Key cardKey = ValueKey<String>('camera-window-card');

  /// How far a control's glyph sits inside its target: the close, the
  /// tools, the gallery and the flip are placed so the glyph meets the
  /// margin.
  static const double glyphInset = 14;

  /// The same at the right edge: the flip's glyph in its 48 target and the
  /// last mode label inside the mode strip.
  static const double endInset = 20;

  /// The left column of the close and the tools.
  static const double sideColumn = 48;

  /// The landscape right column: wide enough for the mode strip.
  static const double rightColumn = 132;
  static const double modesHeight = 44;
  static const double shutterRow = 72;

  final Size window;

  /// The viewfinder card in the window.
  final Rect card;
  final double margin;
  final bool landscape;

  /// The top of the controls (under the status bar) and the room kept above
  /// the window's bottom edge.
  final double top;
  final double bottom;
}

/// The window around a camera or story card on a medium or expanded window
/// (C84): the card's own scene ([child], the camera preview or the picture
/// laid out to fill its box) covering the whole window, blurred and a little
/// dimmed, so the card's sides show the scene rather than bare ground.
class CameraWindowBackdrop extends StatelessWidget {
  const CameraWindowBackdrop({required this.child, super.key});

  final Widget child;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: IgnorePointer(
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            ImageFiltered(
              imageFilter: ui.ImageFilter.blur(sigmaX: 40, sigmaY: 40),
              child: child,
            ),
            ColoredBox(
              color: context.appColors.overlayScrim.withValues(alpha: 0.45),
            ),
          ],
        ),
      ),
    ),
  );
}
