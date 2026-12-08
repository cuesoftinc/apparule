import 'dart:async';

import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/core/data/push_notification_coordinator.dart';
import 'package:apparule/src/core/data/push_notification_service.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_view_model.dart';
import 'package:apparule/src/features/measurements/presentation/vault_view_model.dart';
import 'package:apparule/src/features/orders/presentation/order_detail_view_model.dart';
import 'package:apparule/src/features/orders/presentation/orders_view_model.dart';
import 'package:apparule/src/features/profile/presentation/notifications_view_model.dart';
import 'package:apparule/src/features/profile/presentation/profile_view_model.dart';
import 'package:apparule/src/routing/router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// App-scoped push notification coordinator (F4-8 / #320):
/// - Registers the FCM device token on sign-in / silent session restore
/// - Removes the token on sign-out (called via `AuthRepositoryApi`)
/// - Deep-links tapped order pushes to C8 (`/orders/:id`) and payout pushes
///   to C14 (`/earnings`)
/// - Refreshes the vault & session when a silent `capture_result` push arrives
final Provider<PushNotificationCoordinator>
pushNotificationCoordinatorProvider = Provider<PushNotificationCoordinator>((
  ref,
) {
  final coordinator = PushNotificationCoordinator(
    dio: ref.watch(apiClientProvider),
    pushService: ref.watch(pushNotificationServiceProvider),
    persistenceService: ref.watch(persistenceServiceProvider),
    onNavigate: (location) {
      try {
        unawaited(ref.read(routerProvider).push(location));
      } on Object {
        // Ignore navigation attempts if the router is not mounted yet.
      }
    },
    onCaptureRefresh: (sessionId) {
      ref
        ..invalidate(vaultViewModelProvider)
        ..invalidate(profileViewModelProvider);
    },
    onForegroundNotification: (message) {
      ref
        ..invalidate(ordersTabBadgeProvider)
        ..invalidate(notificationsViewModelProvider);
      if (message.isOrder) {
        ref.invalidate(ordersViewModelProvider);
        if (message.refId case final orderId?) {
          ref.invalidate(orderDetailViewModelProvider(orderId));
        }
      }
      if (message.isPayout) {
        ref
          ..invalidate(earningsViewModelProvider)
          ..invalidate(designerStatusProvider);
      }
    },
  );

  ref.listen(authSessionProvider, (previous, next) {
    final wasSignedIn = previous?.value != null;
    final isSignedIn = next.value != null;
    if (isSignedIn && !wasSignedIn) {
      unawaited(coordinator.startForSignedInUser());
    }
  });

  if (ref.read(authSessionProvider).value != null) {
    unawaited(coordinator.startForSignedInUser());
  }

  ref.onDispose(() => unawaited(coordinator.dispose()));
  return coordinator;
});
