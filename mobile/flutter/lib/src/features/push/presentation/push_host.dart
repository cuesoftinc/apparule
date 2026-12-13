import 'dart:async';

import 'package:apparule/src/features/auth/data/age_gate.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/data/parent_consent_status.dart';
import 'package:apparule/src/features/measurements/presentation/vault_view_model.dart';
import 'package:apparule/src/features/orders/presentation/orders_view_model.dart';
import 'package:apparule/src/features/profile/presentation/notifications_view_model.dart';
import 'package:apparule/src/features/push/data/push_registrar.dart';
import 'package:apparule/src/features/push/data/push_service.dart';
import 'package:apparule/src/features/push/presentation/push_route.dart';
import 'package:apparule/src/routing/routes.dart';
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

  /// The steps before the app (sign-in, age, body, parent approval): the
  /// notification prompt waits until the person is past them.
  late final Set<String> _beforeApp = <String>{
    const SignInRoute().location,
    const EmailCodeRoute().location,
    const AgeConsentRoute().location,
    const BodyChoiceRoute().location,
    const ParentHoldRoute().location,
    const OnboardingRoute().location,
  };

  bool get _approvalCleared {
    final status = ref.read(parentConsentStatusProvider);
    return status.hasValue && !(status.value?.waiting ?? false);
  }

  bool get _inApp {
    final age = ref.read(ageGateProvider);
    return !_beforeApp.contains(
          widget.router.routerDelegate.currentConfiguration.uri.path,
        ) &&
        !age.isLoading &&
        (age.value ?? true) &&
        !(ref.read(bodyGateProvider).value ?? false) &&
        _approvalCleared;
  }

  Future<void> _untilInApp() {
    if (_inApp) return Future<void>.value();
    final done = Completer<void>();
    final subscriptions = <ProviderSubscription<Object?>>[];
    void check() {
      if (done.isCompleted) return;
      if (_inApp || !mounted || _uid == null) {
        widget.router.routerDelegate.removeListener(check);
        for (final subscription in subscriptions) {
          subscription.close();
        }
        done.complete();
      }
    }

    widget.router.routerDelegate.addListener(check);
    subscriptions
      ..add(ref.listenManual(ageGateProvider, (_, _) => check()))
      ..add(ref.listenManual(bodyGateProvider, (_, _) => check()))
      ..add(ref.listenManual(parentConsentStatusProvider, (_, _) => check()));
    return done.future;
  }

  Future<void> _signedIn() async {
    final uid = _uid;
    await _untilInApp();
    if (!mounted || _uid != uid || uid == null) return;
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
