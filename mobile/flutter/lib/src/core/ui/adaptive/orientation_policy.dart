import 'dart:async' show unawaited;
import 'dart:ui' show FlutterView;

import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// Phones stay portrait and large screens rotate: a display whose shortest
/// side is under [WindowClass.mediumMin] dp locks to portrait, anything
/// wider (tablets, iPad, a foldable opened flat) is free.
abstract final class OrientationPolicy {
  /// True when a display this size, in dp, is a phone.
  static bool locksPortrait(Size displayDp) =>
      displayDp.shortestSide < WindowClass.mediumMin;

  /// The orientations the display may take: portrait for a phone, and an
  /// empty list (the system default, every orientation) otherwise.
  static List<DeviceOrientation> allowed(Size displayDp) =>
      locksPortrait(displayDp)
      ? const <DeviceOrientation>[DeviceOrientation.portraitUp]
      : const <DeviceOrientation>[];

  /// The display's size in dp, falling back to the view when the platform
  /// reports no display.
  static Size displayDp(FlutterView view) {
    final display = view.display;
    final ratio = display.devicePixelRatio;
    final pixels = display.size.isEmpty ? view.physicalSize : display.size;
    return ratio > 0 ? pixels / ratio : pixels;
  }
}

/// Applies [OrientationPolicy] once at the app root, again whenever the
/// display or window changes (a foldable folding or unfolding, multi-window).
class OrientationPolicyHost extends StatefulWidget {
  const OrientationPolicyHost({required this.child, super.key});

  final Widget child;

  @override
  State<OrientationPolicyHost> createState() => _OrientationPolicyHostState();
}

class _OrientationPolicyHostState extends State<OrientationPolicyHost>
    with WidgetsBindingObserver {
  List<DeviceOrientation>? _applied;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _apply();
  }

  @override
  void didChangeMetrics() => _apply();

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _apply() {
    final allowed = OrientationPolicy.allowed(
      OrientationPolicy.displayDp(View.of(context)),
    );
    if (_applied != null && listEquals(_applied, allowed)) return;
    _applied = allowed;
    unawaited(SystemChrome.setPreferredOrientations(allowed));
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
