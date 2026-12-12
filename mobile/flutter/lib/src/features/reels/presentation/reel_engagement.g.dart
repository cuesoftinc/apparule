// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'reel_engagement.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The viewer's like, repost and save on Reels, optimistic like the post
/// engagement: a tap flips the Reel's local copy THIS frame, the wanted
/// state is sent in the background (rapid taps coalesce to the last), the
/// server's count reconciles when it lands, and a failure rolls back.
/// Every surface that draws a Reel reads [shown], so the feed card and the
/// Reels player agree.

@ProviderFor(ReelEngagement)
final reelEngagementProvider = ReelEngagementProvider._();

/// The viewer's like, repost and save on Reels, optimistic like the post
/// engagement: a tap flips the Reel's local copy THIS frame, the wanted
/// state is sent in the background (rapid taps coalesce to the last), the
/// server's count reconciles when it lands, and a failure rolls back.
/// Every surface that draws a Reel reads [shown], so the feed card and the
/// Reels player agree.
final class ReelEngagementProvider
    extends $NotifierProvider<ReelEngagement, Map<String, Reel>> {
  /// The viewer's like, repost and save on Reels, optimistic like the post
  /// engagement: a tap flips the Reel's local copy THIS frame, the wanted
  /// state is sent in the background (rapid taps coalesce to the last), the
  /// server's count reconciles when it lands, and a failure rolls back.
  /// Every surface that draws a Reel reads [shown], so the feed card and the
  /// Reels player agree.
  ReelEngagementProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'reelEngagementProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$reelEngagementHash();

  @$internal
  @override
  ReelEngagement create() => ReelEngagement();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Map<String, Reel> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Map<String, Reel>>(value),
    );
  }
}

String _$reelEngagementHash() => r'031d2e2453e6940c611aa4313db368997d08b5d2';

/// The viewer's like, repost and save on Reels, optimistic like the post
/// engagement: a tap flips the Reel's local copy THIS frame, the wanted
/// state is sent in the background (rapid taps coalesce to the last), the
/// server's count reconciles when it lands, and a failure rolls back.
/// Every surface that draws a Reel reads [shown], so the feed card and the
/// Reels player agree.

abstract class _$ReelEngagement extends $Notifier<Map<String, Reel>> {
  Map<String, Reel> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Map<String, Reel>, Map<String, Reel>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Map<String, Reel>, Map<String, Reel>>,
              Map<String, Reel>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
