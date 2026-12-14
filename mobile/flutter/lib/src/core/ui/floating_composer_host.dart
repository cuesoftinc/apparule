import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/floating_glass.dart';
import 'package:material_ui/material_ui.dart';

/// ComposerFloatScope — tells a composer it floats (inside a
/// [FloatingComposerHost]): its pill, strips and chip draw as glass.
class ComposerFloatScope extends InheritedWidget {
  const ComposerFloatScope({required super.child, super.key});

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ComposerFloatScope>() != null;

  @override
  bool updateShouldNotify(ComposerFloatScope oldWidget) => false;
}

/// FloatingComposerHost — a body with a composer that floats over its bottom
/// edge, as iPhone Instagram's DM thread does: a glass pill with a gap under
/// it, the messages running the full height behind it. Used for the iOS chat
/// and order thread, and the composer over a live stream. The body's
/// `MediaQuery` bottom padding grows by the bar's height, so the list's last
/// message rests above the pill; with the keyboard up the bar rides on it.
/// Android chats dock their composer instead (`DockedFooterHost`).
///
/// The host owns no Scaffold: place it in a Scaffold with
/// `resizeToAvoidBottomInset: false`.
class FloatingComposerHost extends StatefulWidget {
  const FloatingComposerHost({
    required this.body,
    required this.bar,
    super.key,
  });

  final Widget body;

  /// The floating bar (a composer with its strips). Its width is the
  /// host's width less [AppLayoutTokens.barMargin] each side unless it sizes
  /// itself narrower, in which case it is centred.
  final Widget bar;

  @override
  State<FloatingComposerHost> createState() => _FloatingComposerHostState();
}

class _FloatingComposerHostState extends State<FloatingComposerHost> {
  final GlobalKey _barKey = GlobalKey();
  double _barHeight = 0;

  void _measure() {
    final box = _barKey.currentContext?.findRenderObject() as RenderBox?;
    final height = box != null && box.hasSize ? box.size.height : 0.0;
    if (height != _barHeight && mounted) setState(() => _barHeight = height);
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final keyboard = media.viewInsets.bottom;
    final offset = keyboard > 0
        ? keyboard + AppLayoutTokens.barBottom
        : floatingBarRestOffset(context);
    final inset = offset + _barHeight + AppSpaceTokens.s8;
    WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    return Stack(
      children: <Widget>[
        Positioned.fill(
          child: MediaQuery(
            data: media.copyWith(
              padding: media.padding.copyWith(bottom: inset),
            ),
            child: widget.body,
          ),
        ),
        Positioned(
          left: AppLayoutTokens.barMargin,
          right: AppLayoutTokens.barMargin,
          bottom: offset,
          child: Center(
            heightFactor: 1,
            child: KeyedSubtree(
              key: _barKey,
              child: ComposerFloatScope(child: widget.bar),
            ),
          ),
        ),
      ],
    );
  }
}
