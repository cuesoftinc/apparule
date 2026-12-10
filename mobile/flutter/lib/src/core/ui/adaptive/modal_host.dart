import 'package:apparule/src/core/ui/adaptive/modal_depth.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// A window-wide navigator drawn over the content column and the rail, where
/// sheets and dialogs of medium and expanded windows open: a card centred on
/// the whole window may be wider than the column, and its scrim dims the
/// rail with the rest. Idle it is offstage, so it touches and hides nothing.
class ModalHost extends StatefulWidget {
  const ModalHost({this.router, super.key});

  /// Provided to what opens here, so its own navigation (`context.push`) works.
  final GoRouter? router;

  /// The host's navigator.
  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>(debugLabel: 'modal host'); // l10n-ok

  /// The context a sheet or dialog opens from: the host's in a framed window
  /// with a host built, else [context] itself.
  static BuildContext contextFor(BuildContext context) {
    final host = navigatorKey.currentContext;
    if (host == null || !host.mounted || context.windowClass.isCompact) {
      return context;
    }
    return host;
  }

  @override
  State<ModalHost> createState() => _ModalHostState();
}

class _ModalHostState extends State<ModalHost> {
  final ValueNotifier<int> _depth = ValueNotifier<int>(0);
  late final ModalDepthObserver _observer = ModalDepthObserver(_depth);

  @override
  void dispose() {
    _depth.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget navigator = ValueListenableBuilder<int>(
      valueListenable: _depth,
      builder: (context, depth, child) => NavigatorPopHandler<Object?>(
        enabled: depth > 0,
        onPopWithResult: (_) =>
            ModalHost.navigatorKey.currentState?.maybePop<Object?>(),
        child: Offstage(offstage: depth == 0, child: child),
      ),
      child: Navigator(
        key: ModalHost.navigatorKey,
        observers: <NavigatorObserver>[_observer],
        onGenerateRoute: (settings) => PageRouteBuilder<void>(
          settings: settings,
          opaque: false,
          transitionDuration: Duration.zero,
          reverseTransitionDuration: Duration.zero,
          pageBuilder: (context, animation, secondaryAnimation) =>
              const SizedBox.shrink(),
        ),
      ),
    );
    final router = widget.router;
    if (router != null) {
      navigator = InheritedGoRouter(goRouter: router, child: navigator);
    }
    return navigator;
  }
}
