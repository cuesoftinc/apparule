// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'capture_facing.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Which lens the body-measurement capture opens on, kept for the app
/// session: the back lens first, so a friend can take the photos, and the
/// last lens the person flipped to after that.

@ProviderFor(CaptureFacing)
final captureFacingProvider = CaptureFacingProvider._();

/// Which lens the body-measurement capture opens on, kept for the app
/// session: the back lens first, so a friend can take the photos, and the
/// last lens the person flipped to after that.
final class CaptureFacingProvider
    extends $NotifierProvider<CaptureFacing, CameraFacing> {
  /// Which lens the body-measurement capture opens on, kept for the app
  /// session: the back lens first, so a friend can take the photos, and the
  /// last lens the person flipped to after that.
  CaptureFacingProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'captureFacingProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$captureFacingHash();

  @$internal
  @override
  CaptureFacing create() => CaptureFacing();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(CameraFacing value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<CameraFacing>(value),
    );
  }
}

String _$captureFacingHash() => r'02fec0aa27042e68d6f0a9290047bb0346f6ac3c';

/// Which lens the body-measurement capture opens on, kept for the app
/// session: the back lens first, so a friend can take the photos, and the
/// last lens the person flipped to after that.

abstract class _$CaptureFacing extends $Notifier<CameraFacing> {
  CameraFacing build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<CameraFacing, CameraFacing>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<CameraFacing, CameraFacing>,
              CameraFacing,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
