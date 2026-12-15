// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'notifications_view_model.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Every unread notification, read once for the Home bell's dot and the
/// Orders tab badge (N250: each read its own at launch). Marking read,
/// clearing a row or blocking someone invalidates this one read.

@ProviderFor(unreadNotifications)
final unreadNotificationsProvider = UnreadNotificationsProvider._();

/// Every unread notification, read once for the Home bell's dot and the
/// Orders tab badge (N250: each read its own at launch). Marking read,
/// clearing a row or blocking someone invalidates this one read.

final class UnreadNotificationsProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<AppNotification>>,
          List<AppNotification>,
          FutureOr<List<AppNotification>>
        >
    with
        $FutureModifier<List<AppNotification>>,
        $FutureProvider<List<AppNotification>> {
  /// Every unread notification, read once for the Home bell's dot and the
  /// Orders tab badge (N250: each read its own at launch). Marking read,
  /// clearing a row or blocking someone invalidates this one read.
  UnreadNotificationsProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'unreadNotificationsProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$unreadNotificationsHash();

  @$internal
  @override
  $FutureProviderElement<List<AppNotification>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<List<AppNotification>> create(Ref ref) {
    return unreadNotifications(ref);
  }
}

String _$unreadNotificationsHash() =>
    r'b7e4a0a5ec669bdb8f373ea5de191aee0d2e5f9d';

/// The MI-16 Orders-tab badge — unread order-kind notifications; C10
/// clears it by marking everything read.

@ProviderFor(ordersTabBadge)
final ordersTabBadgeProvider = OrdersTabBadgeProvider._();

/// The MI-16 Orders-tab badge — unread order-kind notifications; C10
/// clears it by marking everything read.

final class OrdersTabBadgeProvider
    extends $FunctionalProvider<AsyncValue<int>, int, FutureOr<int>>
    with $FutureModifier<int>, $FutureProvider<int> {
  /// The MI-16 Orders-tab badge — unread order-kind notifications; C10
  /// clears it by marking everything read.
  OrdersTabBadgeProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ordersTabBadgeProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ordersTabBadgeHash();

  @$internal
  @override
  $FutureProviderElement<int> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<int> create(Ref ref) {
    return ordersTabBadge(ref);
  }
}

String _$ordersTabBadgeHash() => r'54838081717d6e6439917bf6c1b5bfe876040760';

/// The viewer's following set — the C10 follow-row trailing morph
/// (NotificationRow contract: trailing Follow button on follow kinds)
/// reads it; `FollowGraphController` invalidates it after a morph so the
/// rows re-derive with every other follow surface.

@ProviderFor(viewerFollowingSet)
final viewerFollowingSetProvider = ViewerFollowingSetProvider._();

/// The viewer's following set — the C10 follow-row trailing morph
/// (NotificationRow contract: trailing Follow button on follow kinds)
/// reads it; `FollowGraphController` invalidates it after a morph so the
/// rows re-derive with every other follow surface.

final class ViewerFollowingSetProvider
    extends
        $FunctionalProvider<
          AsyncValue<Set<String>>,
          Set<String>,
          FutureOr<Set<String>>
        >
    with $FutureModifier<Set<String>>, $FutureProvider<Set<String>> {
  /// The viewer's following set — the C10 follow-row trailing morph
  /// (NotificationRow contract: trailing Follow button on follow kinds)
  /// reads it; `FollowGraphController` invalidates it after a morph so the
  /// rows re-derive with every other follow surface.
  ViewerFollowingSetProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'viewerFollowingSetProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$viewerFollowingSetHash();

  @$internal
  @override
  $FutureProviderElement<Set<String>> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<Set<String>> create(Ref ref) {
    return viewerFollowingSet(ref);
  }
}

String _$viewerFollowingSetHash() =>
    r'107e1e886b902316de9fe347fe9cf0104191a2e7';
