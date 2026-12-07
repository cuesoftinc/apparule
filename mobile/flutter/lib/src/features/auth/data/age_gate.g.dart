// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'age_gate.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Whether this device has passed the age step. The router's first sign-in
/// redirect branches on it and primes it at boot, so the flag is resolved
/// by the time a sign-in evaluates the redirect.

@ProviderFor(AgeGate)
final ageGateProvider = AgeGateProvider._();

/// Whether this device has passed the age step. The router's first sign-in
/// redirect branches on it and primes it at boot, so the flag is resolved
/// by the time a sign-in evaluates the redirect.
final class AgeGateProvider extends $AsyncNotifierProvider<AgeGate, bool> {
  /// Whether this device has passed the age step. The router's first sign-in
  /// redirect branches on it and primes it at boot, so the flag is resolved
  /// by the time a sign-in evaluates the redirect.
  AgeGateProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ageGateProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ageGateHash();

  @$internal
  @override
  AgeGate create() => AgeGate();
}

String _$ageGateHash() => r'810b4ff7f9681278126217d07f0f8d82ef85e68e';

/// Whether this device has passed the age step. The router's first sign-in
/// redirect branches on it and primes it at boot, so the flag is resolved
/// by the time a sign-in evaluates the redirect.

abstract class _$AgeGate extends $AsyncNotifier<bool> {
  FutureOr<bool> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<bool>, bool>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<bool>, bool>,
              AsyncValue<bool>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
