// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'post_engagement_overlay.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The viewer's local view of every post they touched (`postId →
/// engagement`): a tap flips it THIS frame, every surface that draws the
/// post reads it, so counts agree on the feed, detail and grids until a
/// refetch brings the server's own values (which then win).

@ProviderFor(PostEngagementOverlay)
final postEngagementOverlayProvider = PostEngagementOverlayProvider._();

/// The viewer's local view of every post they touched (`postId →
/// engagement`): a tap flips it THIS frame, every surface that draws the
/// post reads it, so counts agree on the feed, detail and grids until a
/// refetch brings the server's own values (which then win).
final class PostEngagementOverlayProvider
    extends
        $NotifierProvider<PostEngagementOverlay, Map<String, PostEngagement>> {
  /// The viewer's local view of every post they touched (`postId →
  /// engagement`): a tap flips it THIS frame, every surface that draws the
  /// post reads it, so counts agree on the feed, detail and grids until a
  /// refetch brings the server's own values (which then win).
  PostEngagementOverlayProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'postEngagementOverlayProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$postEngagementOverlayHash();

  @$internal
  @override
  PostEngagementOverlay create() => PostEngagementOverlay();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Map<String, PostEngagement> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Map<String, PostEngagement>>(value),
    );
  }
}

String _$postEngagementOverlayHash() =>
    r'8cf528e8ccbf6710c3a61032718dc107bb17aec5';

/// The viewer's local view of every post they touched (`postId →
/// engagement`): a tap flips it THIS frame, every surface that draws the
/// post reads it, so counts agree on the feed, detail and grids until a
/// refetch brings the server's own values (which then win).

abstract class _$PostEngagementOverlay
    extends $Notifier<Map<String, PostEngagement>> {
  Map<String, PostEngagement> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref =
        this.ref
            as $Ref<Map<String, PostEngagement>, Map<String, PostEngagement>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<
                Map<String, PostEngagement>,
                Map<String, PostEngagement>
              >,
              Map<String, PostEngagement>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
