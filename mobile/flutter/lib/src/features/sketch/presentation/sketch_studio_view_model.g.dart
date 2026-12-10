// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'sketch_studio_view_model.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The designer's sketches. While any is queued or processing the list is
/// read again every [sketchPollIntervalProvider], and stops once all are
/// ready or failed.

@ProviderFor(SketchStudioViewModel)
final sketchStudioViewModelProvider = SketchStudioViewModelProvider._();

/// The designer's sketches. While any is queued or processing the list is
/// read again every [sketchPollIntervalProvider], and stops once all are
/// ready or failed.
final class SketchStudioViewModelProvider
    extends $AsyncNotifierProvider<SketchStudioViewModel, List<GarmentSketch>> {
  /// The designer's sketches. While any is queued or processing the list is
  /// read again every [sketchPollIntervalProvider], and stops once all are
  /// ready or failed.
  SketchStudioViewModelProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'sketchStudioViewModelProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$sketchStudioViewModelHash();

  @$internal
  @override
  SketchStudioViewModel create() => SketchStudioViewModel();
}

String _$sketchStudioViewModelHash() =>
    r'721cdfbe20840d5ef4a9fd7ef69e3946c6420a19';

/// The designer's sketches. While any is queued or processing the list is
/// read again every [sketchPollIntervalProvider], and stops once all are
/// ready or failed.

abstract class _$SketchStudioViewModel
    extends $AsyncNotifier<List<GarmentSketch>> {
  FutureOr<List<GarmentSketch>> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<List<GarmentSketch>>, List<GarmentSketch>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<List<GarmentSketch>>, List<GarmentSketch>>,
              AsyncValue<List<GarmentSketch>>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
