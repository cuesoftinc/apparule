// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'curated_feed_view_model.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The tab the home feed should open on next: a publish asks for Following,
/// where the author's new post leads; the feed consumes the request.

@ProviderFor(FeedLandingTab)
final feedLandingTabProvider = FeedLandingTabProvider._();

/// The tab the home feed should open on next: a publish asks for Following,
/// where the author's new post leads; the feed consumes the request.
final class FeedLandingTabProvider
    extends $NotifierProvider<FeedLandingTab, FeedTab?> {
  /// The tab the home feed should open on next: a publish asks for Following,
  /// where the author's new post leads; the feed consumes the request.
  FeedLandingTabProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'feedLandingTabProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$feedLandingTabHash();

  @$internal
  @override
  FeedLandingTab create() => FeedLandingTab();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(FeedTab? value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<FeedTab?>(value),
    );
  }
}

String _$feedLandingTabHash() => r'1904ba16a2463002dc6d02e4517fe46c71b9de41';

/// The tab the home feed should open on next: a publish asks for Following,
/// where the author's new post leads; the feed consumes the request.

abstract class _$FeedLandingTab extends $Notifier<FeedTab?> {
  FeedTab? build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<FeedTab?, FeedTab?>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<FeedTab?, FeedTab?>,
              FeedTab?,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
