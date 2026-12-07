// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'age_consent_repository.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Overridden per entrypoint (di.dart).

@ProviderFor(ageConsentRepository)
final ageConsentRepositoryProvider = AgeConsentRepositoryProvider._();

/// Overridden per entrypoint (di.dart).

final class AgeConsentRepositoryProvider
    extends
        $FunctionalProvider<
          AgeConsentRepository,
          AgeConsentRepository,
          AgeConsentRepository
        >
    with $Provider<AgeConsentRepository> {
  /// Overridden per entrypoint (di.dart).
  AgeConsentRepositoryProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ageConsentRepositoryProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ageConsentRepositoryHash();

  @$internal
  @override
  $ProviderElement<AgeConsentRepository> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  AgeConsentRepository create(Ref ref) {
    return ageConsentRepository(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(AgeConsentRepository value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<AgeConsentRepository>(value),
    );
  }
}

String _$ageConsentRepositoryHash() =>
    r'15ff754521c44800ae31ee07212794b263f3b45d';
