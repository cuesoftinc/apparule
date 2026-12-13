import 'dart:async';

import 'package:apparule/src/core/ui/toast.dart';
import 'package:material_ui/material_ui.dart';

/// A toast at the top centre of a medium or expanded window (Figma iPad
/// toasts): a 360 wide pill 33 from the top that fades after [duration].
/// Showing another replaces the one on screen.
void showTopToast(
  BuildContext context, {
  required String message,
  ToastKind kind = ToastKind.info,
  Duration duration = const Duration(seconds: 3),
}) {
  _current?.remove();
  final overlay = Overlay.of(context, rootOverlay: true);
  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (context) => Positioned(
      top: MediaQuery.paddingOf(context).top + 33,
      left: 0,
      right: 0,
      child: IgnorePointer(
        child: Center(
          child: SizedBox(
            width: 360,
            child: Material(
              type: MaterialType.transparency,
              child: AppToast(message: message, kind: kind),
            ),
          ),
        ),
      ),
    ),
  );
  _current = entry;
  overlay.insert(entry);
  unawaited(
    Future<void>.delayed(duration).then((_) {
      if (entry.mounted) entry.remove();
      if (_current == entry) _current = null;
    }),
  );
}

OverlayEntry? _current;
