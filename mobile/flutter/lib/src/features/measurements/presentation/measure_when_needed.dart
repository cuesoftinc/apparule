import 'dart:async';

import 'package:apparule/src/features/clients/data/client_book_repository.dart';
import 'package:apparule/src/features/measurements/presentation/capture_launcher.dart';
import 'package:apparule/src/features/measurements/presentation/vault_view_model.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// R7: where the person was when Try On or Order sent them to measure. A
/// saved capture goes back there instead of the vault. Null otherwise.
class CaptureReturnTo extends Notifier<String?> {
  @override
  String? build() => null;

  /// Sets where a saved capture goes back to; null clears it.
  // ignore: use_setters_to_change_properties, a setter cannot be called from a read notifier
  void set(String? location) => state = location;
}

final NotifierProvider<CaptureReturnTo, String?> captureReturnToProvider =
    NotifierProvider<CaptureReturnTo, String?>(CaptureReturnTo.new);

/// R7: true when the person has measurements and the action may go on. With
/// none, the capture flow opens and the saved capture returns to where they
/// were; the action is false now and they tap it again once measured. A
/// vault that cannot be read lets the action go on.
///
/// [context] is the screen that asked; its container is read, never a
/// caller's ref, so a sheet that closes during the read cannot kill the
/// action (the dead Take Measurements of the ➕ sheet).
Future<bool> ensureMeasured(BuildContext context) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final vault = container.listen(vaultViewModelProvider.future, (_, _) {});
  final List<Object?> sessions;
  try {
    sessions = await vault.read();
  } on Object {
    return true;
  } finally {
    vault.close();
  }
  if (sessions.isNotEmpty) return true;
  if (!context.mounted) return false;
  final returnTo = container.read(captureReturnToProvider.notifier)
    ..set(GoRouterState.of(context).uri.toString());
  await launchCaptureFlow(context);
  // Left without saving: the next save goes to the vault as before.
  returnTo.set(null);
  return false;
}

/// Runs [proceed] when the person is measured, else opens the capture flow.
void whenMeasured(BuildContext context, VoidCallback proceed) =>
    unawaited(() async {
      if (await ensureMeasured(context) && context.mounted) proceed();
    }());

/// After a capture or a manual entry saves: back to where Try On or Order sent
/// the person (R7), else the vault.
void goAfterSave(BuildContext context, WidgetRef ref) {
  // A designer measuring a client goes back to the client's page (R21).
  if (ref.read(clientTargetProvider) != null) {
    if (context.canPop()) context.pop();
    return;
  }
  final back = ref.read(captureReturnToProvider);
  if (back == null) {
    const VaultRoute().go(context);
    return;
  }
  ref.read(captureReturnToProvider.notifier).set(null);
  context.go(back);
}
