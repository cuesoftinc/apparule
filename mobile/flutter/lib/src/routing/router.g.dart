// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'router.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The app router (mobile-implementation.md §5): typed routes, a
/// StatefulShellRoute tab shell, and one top-level auth redirect.
///
/// The redirect is LIVE (auth cutover): every route except `/signin`
/// gates behind sign-in, and a signed-in user never sees `/signin` —
/// replacing the legacy push-only Navigator 1.0 chains (CV-7).
/// `refreshListenable` is bound to the session provider, so sign-in and
/// sign-out re-evaluate the redirect without manual navigation.
///
/// A held account (13 to 17, no parent's approval yet) is kept on its Parent
/// Approval screen from every route, and leaves it once a parent approves.
///
/// A shared link (`/p/{id}` and the other paths in `share_link_routes.dart`)
/// opened while signed out is remembered through sign-in and the age step,
/// then opened in place of the feed.
///
/// A signed-out launch that has not yet left the first-run onboarding
/// (C36) is sent to `/welcome` first; leaving it flips the persisted flag
/// and the redirect then lands on `/signin`. A signed-in user is never
/// forced into it, and the route stays open so it can be replayed.

@ProviderFor(router)
final routerProvider = RouterProvider._();

/// The app router (mobile-implementation.md §5): typed routes, a
/// StatefulShellRoute tab shell, and one top-level auth redirect.
///
/// The redirect is LIVE (auth cutover): every route except `/signin`
/// gates behind sign-in, and a signed-in user never sees `/signin` —
/// replacing the legacy push-only Navigator 1.0 chains (CV-7).
/// `refreshListenable` is bound to the session provider, so sign-in and
/// sign-out re-evaluate the redirect without manual navigation.
///
/// A held account (13 to 17, no parent's approval yet) is kept on its Parent
/// Approval screen from every route, and leaves it once a parent approves.
///
/// A shared link (`/p/{id}` and the other paths in `share_link_routes.dart`)
/// opened while signed out is remembered through sign-in and the age step,
/// then opened in place of the feed.
///
/// A signed-out launch that has not yet left the first-run onboarding
/// (C36) is sent to `/welcome` first; leaving it flips the persisted flag
/// and the redirect then lands on `/signin`. A signed-in user is never
/// forced into it, and the route stays open so it can be replayed.

final class RouterProvider
    extends $FunctionalProvider<GoRouter, GoRouter, GoRouter>
    with $Provider<GoRouter> {
  /// The app router (mobile-implementation.md §5): typed routes, a
  /// StatefulShellRoute tab shell, and one top-level auth redirect.
  ///
  /// The redirect is LIVE (auth cutover): every route except `/signin`
  /// gates behind sign-in, and a signed-in user never sees `/signin` —
  /// replacing the legacy push-only Navigator 1.0 chains (CV-7).
  /// `refreshListenable` is bound to the session provider, so sign-in and
  /// sign-out re-evaluate the redirect without manual navigation.
  ///
  /// A held account (13 to 17, no parent's approval yet) is kept on its Parent
  /// Approval screen from every route, and leaves it once a parent approves.
  ///
  /// A shared link (`/p/{id}` and the other paths in `share_link_routes.dart`)
  /// opened while signed out is remembered through sign-in and the age step,
  /// then opened in place of the feed.
  ///
  /// A signed-out launch that has not yet left the first-run onboarding
  /// (C36) is sent to `/welcome` first; leaving it flips the persisted flag
  /// and the redirect then lands on `/signin`. A signed-in user is never
  /// forced into it, and the route stays open so it can be replayed.
  RouterProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'routerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$routerHash();

  @$internal
  @override
  $ProviderElement<GoRouter> $createElement($ProviderPointer pointer) =>
      $ProviderElement(pointer);

  @override
  GoRouter create(Ref ref) {
    return router(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(GoRouter value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<GoRouter>(value),
    );
  }
}

String _$routerHash() => r'2af5d31df8845c256e6a0b3f0125fe3316e315c1';
