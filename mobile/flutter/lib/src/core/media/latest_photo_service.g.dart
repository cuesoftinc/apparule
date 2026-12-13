// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'latest_photo_service.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Overridden per entrypoint (di.dart): the fake set carries
/// `LatestPhotoServiceFake`; prod swaps in `LatestPhotoServiceLive`.

@ProviderFor(latestPhotoService)
final latestPhotoServiceProvider = LatestPhotoServiceProvider._();

/// Overridden per entrypoint (di.dart): the fake set carries
/// `LatestPhotoServiceFake`; prod swaps in `LatestPhotoServiceLive`.

final class LatestPhotoServiceProvider
    extends
        $FunctionalProvider<
          LatestPhotoService,
          LatestPhotoService,
          LatestPhotoService
        >
    with $Provider<LatestPhotoService> {
  /// Overridden per entrypoint (di.dart): the fake set carries
  /// `LatestPhotoServiceFake`; prod swaps in `LatestPhotoServiceLive`.
  LatestPhotoServiceProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'latestPhotoServiceProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$latestPhotoServiceHash();

  @$internal
  @override
  $ProviderElement<LatestPhotoService> $createElement(
    $ProviderPointer pointer,
  ) => $ProviderElement(pointer);

  @override
  LatestPhotoService create(Ref ref) {
    return latestPhotoService(ref);
  }

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(LatestPhotoService value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<LatestPhotoService>(value),
    );
  }
}

String _$latestPhotoServiceHash() =>
    r'969584bea4547019ba8a84aad2291b63bafdd753';
