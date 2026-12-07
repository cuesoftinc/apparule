// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'auth_providers.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The providers the Welcome screen offers; the default is every method (the
/// fakes), and `API_URL` runs swap in [fetchAuthProviders] (di.dart).

@ProviderFor(authProviders)
final authProvidersProvider = AuthProvidersProvider._();

/// The providers the Welcome screen offers; the default is every method (the
/// fakes), and `API_URL` runs swap in [fetchAuthProviders] (di.dart).

final class AuthProvidersProvider
    extends
        $FunctionalProvider<
          AsyncValue<AuthProviders>,
          AuthProviders,
          FutureOr<AuthProviders>
        >
    with $FutureModifier<AuthProviders>, $FutureProvider<AuthProviders> {
  /// The providers the Welcome screen offers; the default is every method (the
  /// fakes), and `API_URL` runs swap in [fetchAuthProviders] (di.dart).
  AuthProvidersProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'authProvidersProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$authProvidersHash();

  @$internal
  @override
  $FutureProviderElement<AuthProviders> $createElement(
    $ProviderPointer pointer,
  ) => $FutureProviderElement(pointer);

  @override
  FutureOr<AuthProviders> create(Ref ref) {
    return authProviders(ref);
  }
}

String _$authProvidersHash() => r'db0be8b1f849c5a316ff15e6e2e5844fdbb762d8';
