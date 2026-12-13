// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'designer_onboarding_view_model.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// C13 intro — create the designer profile, then hand off to the payout
/// form ("Post right away — add banking details when you're ready").

@ProviderFor(DesignerOnboardingViewModel)
final designerOnboardingViewModelProvider =
    DesignerOnboardingViewModelProvider._();

/// C13 intro — create the designer profile, then hand off to the payout
/// form ("Post right away — add banking details when you're ready").
final class DesignerOnboardingViewModelProvider
    extends
        $AsyncNotifierProvider<DesignerOnboardingViewModel, OnboardingPrefill> {
  /// C13 intro — create the designer profile, then hand off to the payout
  /// form ("Post right away — add banking details when you're ready").
  DesignerOnboardingViewModelProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'designerOnboardingViewModelProvider',
        isAutoDispose: true,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$designerOnboardingViewModelHash();

  @$internal
  @override
  DesignerOnboardingViewModel create() => DesignerOnboardingViewModel();
}

String _$designerOnboardingViewModelHash() =>
    r'fad692e264738c11054a41a2a28f4a1832761fca';

/// C13 intro — create the designer profile, then hand off to the payout
/// form ("Post right away — add banking details when you're ready").

abstract class _$DesignerOnboardingViewModel
    extends $AsyncNotifier<OnboardingPrefill> {
  FutureOr<OnboardingPrefill> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref as $Ref<AsyncValue<OnboardingPrefill>, OnboardingPrefill>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<OnboardingPrefill>, OnboardingPrefill>,
              AsyncValue<OnboardingPrefill>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
