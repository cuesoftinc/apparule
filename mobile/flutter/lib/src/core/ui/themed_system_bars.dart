import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The one owner of the status and navigation bar style. Every style comes
/// from an `AnnotatedRegion` the framework finds under the bars after each
/// frame, so a route's style applies while it is on top and the route
/// below takes over the moment it pops; nothing calls
/// `SystemChrome.setSystemUIOverlayStyle` by hand.
///
/// [ThemedSystemBars] wraps the app: dark icons in Light, light icons in
/// Dark. A route over full-screen media (cameras, Reels, stories, the
/// picture viewers) wraps itself in [MediaSystemBars].
///
/// The framework sends a style only when it differs from the last one it
/// sent, but a system prompt (camera, microphone or photo access) or another
/// app can leave the bars drawn in its own style. So whenever the app comes
/// back to the front the current style is sent again, and the bars never
/// stay white on a white page.
class ThemedSystemBars extends StatefulWidget {
  const ThemedSystemBars({required this.child, super.key});

  final Widget child;

  /// The app's own style for [brightness]: icons that read on its ground.
  static SystemUiOverlayStyle styleFor(Brightness brightness) =>
      (brightness == Brightness.dark
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark)
          .copyWith(statusBarColor: const Color(0x00000000));

  @override
  State<ThemedSystemBars> createState() => _ThemedSystemBarsState();
}

class _ThemedSystemBarsState extends State<ThemedSystemBars>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) resendSystemBarsStyle();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: ThemedSystemBars.styleFor(Theme.of(context).brightness),
      child: widget.child,
    );
  }
}

/// Light status and navigation bar icons for a route drawn over full-screen
/// media. Only the route's own subtree carries it, so popping the route
/// hands the bars back to the page below.
class MediaSystemBars extends StatelessWidget {
  const MediaSystemBars({required this.child, super.key});

  final Widget child;

  static const SystemUiOverlayStyle style = SystemUiOverlayStyle(
    statusBarColor: Color(0x00000000),
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: Color(0xFF000000),
    systemNavigationBarIconBrightness: Brightness.light,
  );

  @override
  Widget build(BuildContext context) =>
      AnnotatedRegion<SystemUiOverlayStyle>(value: style, child: child);
}

/// Sends the style under the bars to the platform again on the next frame,
/// even when it equals the last one sent: the record of what was sent is
/// cleared (the framework's own reset for a re-attached app), then a frame
/// lets the view send what it finds under the bars.
void resendSystemBarsStyle() {
  SystemChrome.handleAppLifecycleStateChanged(AppLifecycleState.detached);
  // The record clears in a microtask; the frame after it sends the style.
  scheduleMicrotask(WidgetsBinding.instance.scheduleForcedFrame);
}
