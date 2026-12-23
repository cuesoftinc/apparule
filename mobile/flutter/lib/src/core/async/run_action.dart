import 'package:apparule/src/core/data/upload_failure.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/upload_failure_text.dart';
import 'package:material_ui/material_ui.dart';

/// The one mutation-failure seam for screens (the audit's CLASS 4 lock —
/// the mobile mirror of web's `run()`): await the [action]; on failure
/// roll back, toast, and report `false` so the caller keeps the user's
/// input (composers clear ONLY on success).
///
/// Order of operations on failure: [rollback] first (the surface returns
/// to its pre-action truth), then the toast ([failureText],
/// defaulting to the shared l10n copy; [failureTextFor] may name a feature's
/// own failure first; an upload that failed for a named
/// reason says that reason, `uploadFailureText`). Errors are swallowed after
/// the toast — `runAction` IS the handler; nothing rethrows into the zone.
/// The catch is deliberately `on Object`: fake repositories signal
/// illegal lifecycle moves with [StateError] (an `Error`), and a silent
/// wedge is worse than a broad catch at the UI boundary.
Future<bool> runAction(
  BuildContext context,
  Future<void> Function() action, {
  VoidCallback? rollback,
  String? failureText,
  String? Function(Object error)? failureTextFor,
}) async {
  try {
    await action();
    return true;
  } on Object catch (error) {
    rollback?.call();
    if (context.mounted) {
      showAppToast(
        context,
        error is UploadFailure && error.kind != UploadFailureKind.unknown
            ? uploadFailureText(context.l10n, error)
            : failureTextFor?.call(error) ??
                  failureText ??
                  context.l10n.actionFailedToast,
        kind: ToastKind.error,
      );
    }
    return false;
  }
}
