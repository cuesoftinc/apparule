// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'try_on_view_model.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// Try On's ViewModel for one post: reads the look, asks for the
/// photo-realistic picture of the shopper in it (polling while it is made)
/// and for the garment to be fitted to the shopper's own 3D body (polling
/// while it processes), and holds the fabric and colour the shopper picks. A
/// garment's bust or chest point reads the body's own torso measure.

@ProviderFor(TryOnViewModel)
final tryOnViewModelProvider = TryOnViewModelFamily._();

/// Try On's ViewModel for one post: reads the look, asks for the
/// photo-realistic picture of the shopper in it (polling while it is made)
/// and for the garment to be fitted to the shopper's own 3D body (polling
/// while it processes), and holds the fabric and colour the shopper picks. A
/// garment's bust or chest point reads the body's own torso measure.
final class TryOnViewModelProvider
    extends $NotifierProvider<TryOnViewModel, TryOnState> {
  /// Try On's ViewModel for one post: reads the look, asks for the
  /// photo-realistic picture of the shopper in it (polling while it is made)
  /// and for the garment to be fitted to the shopper's own 3D body (polling
  /// while it processes), and holds the fabric and colour the shopper picks. A
  /// garment's bust or chest point reads the body's own torso measure.
  TryOnViewModelProvider._({
    required TryOnViewModelFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'tryOnViewModelProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$tryOnViewModelHash();

  @override
  String toString() {
    return r'tryOnViewModelProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  TryOnViewModel create() => TryOnViewModel();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(TryOnState value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<TryOnState>(value),
    );
  }

  @override
  bool operator ==(Object other) {
    return other is TryOnViewModelProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$tryOnViewModelHash() => r'aa2b50bbb5b8739b7a1fe048da9ccf61f487a6a6';

/// Try On's ViewModel for one post: reads the look, asks for the
/// photo-realistic picture of the shopper in it (polling while it is made)
/// and for the garment to be fitted to the shopper's own 3D body (polling
/// while it processes), and holds the fabric and colour the shopper picks. A
/// garment's bust or chest point reads the body's own torso measure.

final class TryOnViewModelFamily extends $Family
    with
        $ClassFamilyOverride<
          TryOnViewModel,
          TryOnState,
          TryOnState,
          TryOnState,
          String
        > {
  TryOnViewModelFamily._()
    : super(
        retry: null,
        name: r'tryOnViewModelProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// Try On's ViewModel for one post: reads the look, asks for the
  /// photo-realistic picture of the shopper in it (polling while it is made)
  /// and for the garment to be fitted to the shopper's own 3D body (polling
  /// while it processes), and holds the fabric and colour the shopper picks. A
  /// garment's bust or chest point reads the body's own torso measure.

  TryOnViewModelProvider call(String postId) =>
      TryOnViewModelProvider._(argument: postId, from: this);

  @override
  String toString() => r'tryOnViewModelProvider';
}

/// Try On's ViewModel for one post: reads the look, asks for the
/// photo-realistic picture of the shopper in it (polling while it is made)
/// and for the garment to be fitted to the shopper's own 3D body (polling
/// while it processes), and holds the fabric and colour the shopper picks. A
/// garment's bust or chest point reads the body's own torso measure.

abstract class _$TryOnViewModel extends $Notifier<TryOnState> {
  late final _$args = ref.$arg as String;
  String get postId => _$args;

  TryOnState build(String postId);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<TryOnState, TryOnState>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<TryOnState, TryOnState>,
              TryOnState,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
