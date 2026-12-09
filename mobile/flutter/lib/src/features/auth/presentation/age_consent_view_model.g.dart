// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'age_consent_view_model.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The age step's ViewModel (1:1 with `AgeConsentScreen`): idle → loading →
/// idle/error around the answer being recorded.

@ProviderFor(AgeConsentViewModel)
final ageConsentViewModelProvider = AgeConsentViewModelProvider._();

/// The age step's ViewModel (1:1 with `AgeConsentScreen`): idle → loading →
/// idle/error around the answer being recorded.
final class AgeConsentViewModelProvider
    extends $AsyncNotifierProvider<AgeConsentViewModel, void> {
  /// The age step's ViewModel (1:1 with `AgeConsentScreen`): idle → loading →
  /// idle/error around the answer being recorded.
  AgeConsentViewModelProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'ageConsentViewModelProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$ageConsentViewModelHash();

  @$internal
  @override
  AgeConsentViewModel create() => AgeConsentViewModel();
}

String _$ageConsentViewModelHash() =>
    r'010127c417574acdef747659deabe8968410f610';

/// The age step's ViewModel (1:1 with `AgeConsentScreen`): idle → loading →
/// idle/error around the answer being recorded.

abstract class _$AgeConsentViewModel extends $AsyncNotifier<void> {
  FutureOr<void> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<void>, void>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<void>, void>,
              AsyncValue<void>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
