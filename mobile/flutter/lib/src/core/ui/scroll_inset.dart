import 'package:material_ui/material_ui.dart';

/// [base] with the bottom system inset (home indicator, gesture bar) added,
/// for a scroller that runs to the bottom edge of the screen: its last row
/// stops clear of the inset while the list still scrolls behind it. Inside a
/// pinned-actions page the inset is already consumed and nothing is added.
EdgeInsets appScrollPadding(BuildContext context, EdgeInsets base) =>
    base.copyWith(bottom: base.bottom + MediaQuery.paddingOf(context).bottom);

/// Fades the top [height] of [child] so scrolled content eases out under a
/// pinned header instead of ending on a hard edge.
class AppScrollEdgeFade extends StatelessWidget {
  const AppScrollEdgeFade({required this.child, this.height = 12, super.key});

  final Widget child;
  final double height;

  @override
  Widget build(BuildContext context) {
    return ShaderMask(
      blendMode: BlendMode.dstIn,
      shaderCallback: (bounds) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const <Color>[Color(0x00FFFFFF), Color(0xFFFFFFFF)],
        stops: <double>[0, (height / bounds.height).clamp(0, 1)],
      ).createShader(bounds),
      child: child,
    );
  }
}
