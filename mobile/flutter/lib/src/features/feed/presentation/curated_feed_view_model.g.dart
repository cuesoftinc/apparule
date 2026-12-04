// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'curated_feed_view_model.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The For You and Runways tabs: every post, nearest designers first, the
/// Runways tab narrowed to the runway tag. Engagement mutations route through
/// `EngagementActions`, whose fan-out invalidates this family.

@ProviderFor(curatedFeedViewModel)
final curatedFeedViewModelProvider = CuratedFeedViewModelFamily._();

/// The For You and Runways tabs: every post, nearest designers first, the
/// Runways tab narrowed to the runway tag. Engagement mutations route through
/// `EngagementActions`, whose fan-out invalidates this family.

final class CuratedFeedViewModelProvider
    extends
        $FunctionalProvider<
          AsyncValue<List<Post>>,
          List<Post>,
          FutureOr<List<Post>>
        >
    with $FutureModifier<List<Post>>, $FutureProvider<List<Post>> {
  /// The For You and Runways tabs: every post, nearest designers first, the
  /// Runways tab narrowed to the runway tag. Engagement mutations route through
  /// `EngagementActions`, whose fan-out invalidates this family.
  CuratedFeedViewModelProvider._({
    required CuratedFeedViewModelFamily super.from,
    required FeedTab super.argument,
  }) : super(
         retry: null,
         name: r'curatedFeedViewModelProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$curatedFeedViewModelHash();

  @override
  String toString() {
    return r'curatedFeedViewModelProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  $FutureProviderElement<List<Post>> $createElement($ProviderPointer pointer) =>
      $FutureProviderElement(pointer);

  @override
  FutureOr<List<Post>> create(Ref ref) {
    final argument = this.argument as FeedTab;
    return curatedFeedViewModel(ref, argument);
  }

  @override
  bool operator ==(Object other) {
    return other is CuratedFeedViewModelProvider && other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$curatedFeedViewModelHash() =>
    r'5bb291539ec60bd391ac93c8ca609c15fbcc3263';

/// The For You and Runways tabs: every post, nearest designers first, the
/// Runways tab narrowed to the runway tag. Engagement mutations route through
/// `EngagementActions`, whose fan-out invalidates this family.

final class CuratedFeedViewModelFamily extends $Family
    with $FunctionalFamilyOverride<FutureOr<List<Post>>, FeedTab> {
  CuratedFeedViewModelFamily._()
    : super(
        retry: null,
        name: r'curatedFeedViewModelProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// The For You and Runways tabs: every post, nearest designers first, the
  /// Runways tab narrowed to the runway tag. Engagement mutations route through
  /// `EngagementActions`, whose fan-out invalidates this family.

  CuratedFeedViewModelProvider call(FeedTab tab) =>
      CuratedFeedViewModelProvider._(argument: tab, from: this);

  @override
  String toString() => r'curatedFeedViewModelProvider';
}
