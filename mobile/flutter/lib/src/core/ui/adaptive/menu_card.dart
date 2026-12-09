import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/adaptive/modal_host.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:material_ui/material_ui.dart';

/// A menu of medium and expanded windows (Figma Create Menu): a 320 wide
/// card, every corner 20, centred on the window over a clear scrim, a tap
/// outside closing it. Rows are `MenuItem`s in [child].
Future<T?> showMenuCard<T>(
  BuildContext context, {
  required Widget child,
  double width = 320,
}) => Sheet.showCard<T>(
  context,
  barrierColor: const Color(0x00000000),
  (context) => MenuCard(width: width, child: child),
);

/// A menu of medium and expanded windows opened from [anchor] (the rail's
/// Create item): the card of [showMenuCard] standing beside the item, at its
/// right, centred on it and kept inside the window, as the web draws the same
/// Figma Create Menu. The page stays undimmed and a tap outside closes it.
Future<T?> showMenuBeside<T>(
  BuildContext context, {
  required BuildContext anchor,
  required Widget child,
  double width = 320,
}) {
  final host = ModalHost.contextFor(context);
  final ground = Navigator.of(
    host,
    rootNavigator: true,
  ).context.findRenderObject();
  final item = anchor.findRenderObject();
  var rect = Rect.zero;
  if (item is RenderBox && ground is RenderBox && item.hasSize) {
    rect = Rect.fromPoints(
      ground.globalToLocal(item.localToGlobal(Offset.zero)),
      ground.globalToLocal(
        item.localToGlobal(item.size.bottomRight(Offset.zero)),
      ),
    );
  }
  return showGeneralDialog<T>(
    context: host,
    barrierDismissible: true,
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    barrierColor: const Color(0x00000000),
    transitionBuilder: (context, animation, secondaryAnimation, child) =>
        FadeTransition(opacity: animation, child: child),
    pageBuilder: (context, animation, secondaryAnimation) => Material(
      type: MaterialType.transparency,
      child: CustomSingleChildLayout(
        delegate: _BesideLayout(
          anchor: rect,
          padding: MediaQuery.paddingOf(context),
        ),
        child: MenuCard(width: width, centred: false, child: child),
      ),
    ),
  );
}

class _BesideLayout extends SingleChildLayoutDelegate {
  const _BesideLayout({required this.anchor, required this.padding});

  final Rect anchor;
  final EdgeInsets padding;

  static const double _gap = 8;
  static const double _edge = 16;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final left = (anchor.right + _gap).clamp(
      _edge + padding.left,
      (size.width - padding.right - _edge - childSize.width).clamp(
        0.0,
        size.width,
      ),
    );
    final top = (anchor.center.dy - childSize.height / 2).clamp(
      padding.top + _edge,
      (size.height - padding.bottom - _edge - childSize.height).clamp(
        0.0,
        size.height,
      ),
    );
    return Offset(left.toDouble(), top.toDouble());
  }

  @override
  bool shouldRelayout(_BesideLayout old) =>
      anchor != old.anchor || padding != old.padding;
}

/// The card of [showMenuCard].
class MenuCard extends StatelessWidget {
  const MenuCard({
    required this.child,
    this.width = 320,
    this.centred = true,
    super.key,
  });

  final Widget child;
  final double width;

  /// Centred on the window; false leaves the placing to the parent.
  final bool centred;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final radius = BorderRadius.circular(theme.extension<AppRadii>()!.xl);
    final card = SizedBox(
      width: width,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: colors.bgSurface,
          borderRadius: radius,
          border: Border.all(color: colors.lineHairline),
          boxShadow: <BoxShadow>[
            BoxShadow(
              color: colors.overlayShadow,
              blurRadius: 24,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: child,
          ),
        ),
      ),
    );
    return centred ? Center(child: card) : card;
  }
}
