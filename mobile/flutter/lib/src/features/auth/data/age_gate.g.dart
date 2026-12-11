// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'age_gate.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Whether the signed-in account has answered the age question (D72): the
/// answer is the account's, read again for every session, so a second
/// account on the same device is asked and one that answered is not. The
/// sign-in redirect waits while it reads and goes on when the read fails.

@ProviderFor(AgeGate)
final ageGateProvider = AgeGateProvider._();

/// Whether the signed-in account has answered the age question (D72): the
/// answer is the account's, read again for every session, so a second
/// account on the same device is asked and one that answered is not. The
/// sign-in redirect waits while it reads and goes on when the read fails.
final class AgeGateProvider extends $AsyncNotifierProvider<AgeGate, bool> {
  /// Whether the signed-in account has answered the age question (D72): the
  /// answer is the account's, read again for every session, so a second
  /// account on the same device is asked and one that answered is not. The
  /// sign-in redirect waits while it reads and goes on when the read fails.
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

String _$ageGateHash() => r'12fd0a836854abd346bbed904033675bb9e07ba8';

/// Whether the signed-in account has answered the age question (D72): the
/// answer is the account's, read again for every session, so a second
/// account on the same device is asked and one that answered is not. The
/// sign-in redirect waits while it reads and goes on when the read fails.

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
