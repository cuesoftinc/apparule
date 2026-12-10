import 'dart:async';

import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/measurements/presentation/vault_view_model.dart';
import 'package:apparule/src/features/orders/presentation/orders_view_model.dart';
import 'package:apparule/src/features/profile/presentation/notifications_view_model.dart';
import 'package:apparule/src/features/push/data/push_registrar.dart';
import 'package:apparule/src/features/push/data/push_service.dart';
import 'package:apparule/src/features/push/presentation/push_route.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Wires push to the signed-in app: the token goes to the account after
/// sign-in, a tapped notification opens its screen, and a message that
/// arrives with the app open refreshes what it changed (a measurement result,
/// the order list, the activity sheet).
class PushHost extends ConsumerStatefulWidget {
  const PushHost({required this.router, required this.child, super.key});

  final GoRouter router;
  final Widget child;

  @override
  ConsumerState<PushHost> createState() => _PushHostState();
}

class _PushHostState extends ConsumerState<PushHost> {
  final List<StreamSubscription<Object?>> _subscriptions =
      <StreamSubscription<Object?>>[];
  String? _uid;

  @override
  void initState() {
    super.initState();
    final service = ref.read(pushServiceProvider);
    _subscriptions
      ..add(
        service.tokenRefreshes.listen((token) {
          if (_uid != null) {
            unawaited(ref.read(pushRegistrarProvider).register(token));
          }
        }, onError: (Object _) {}),
      )
      ..add(service.opened.listen(_open, onError: (Object _) {}))
      ..add(service.received.listen(_received, onError: (Object _) {}));
    ref.listenManual(authSessionProvider, (_, next) {
      final uid = next.value?.uid;
      if (uid == _uid) return;
      _uid = uid;
      if (uid != null) unawaited(_signedIn());
    }, fireImmediately: true);
  }

  Future<void> _signedIn() async {
    await ref.read(pushRegistrarProvider).start();
    final initial = await ref.read(pushServiceProvider).initialMessage();
    if (initial != null && mounted) _open(initial);
  }

  void _open(PushMessage message) {
    if (_uid == null) return;
    final route = pushRoute(message.data);
    if (route != null) unawaited(widget.router.push<void>(route.location));
  }

  void _received(PushMessage message) {
    if (_uid == null) return;
    ref.invalidate(notificationsViewModelProvider);
    switch (message.kind) {
      case 'capture_result':
        ref.invalidate(vaultViewModelProvider);
      case 'quote' || 'status_change' || 'payout':
        ref.invalidate(ordersViewModelProvider);
    }
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
