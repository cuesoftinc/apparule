// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'follow_list_view_model.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// The MI-7 follow morph façade — optimistic by construction (the
/// interaction audit's CLASS 1 + CLASS 2 locks): ONE mutation path into
/// the social graph, and `ref.invalidate` on follow surfaces outside
/// this façade is banned.
///
/// State is the viewer's local follow OVERLAY (`username → follows`):
/// [setFollow] flips it SYNCHRONOUSLY — watching rows morph this frame,
/// never after a round-trip (D18/D19/D58) — then reconciles with the
/// repository. Failure rolls the overlay back and rethrows so callers
/// toast via `runAction`. Surfaces render
/// `overlay[username] ?? serverValue`.
///
/// DECLARED invalidation fan-out — follow/unfollow ⇒
///   · [followListProvider] (C12 lists, whole family),
///   · [publicProfileViewModelProvider] (C9 public headers),
///   · [profileViewModelProvider] (C9 own counts),
///   · [exploreViewModelProvider] and [exploreDesignersProvider] (C3 sections),
///   · [viewerFollowingSetProvider] (C10 rows),
///   · [homeFeedListProvider] and [storyTrayProvider] (D02: the
///     mounted Home branch must re-derive — new follows' posts and rings
///     appear without a restart).
/// The two-surface contract test pins this list; extending the fan-out
/// means extending the test.
///
/// keepAlive: the overlay is session truth and the Ref must not unmount
/// across the repository await.

@ProviderFor(FollowGraphController)
final followGraphControllerProvider = FollowGraphControllerProvider._();

/// The MI-7 follow morph façade — optimistic by construction (the
/// interaction audit's CLASS 1 + CLASS 2 locks): ONE mutation path into
/// the social graph, and `ref.invalidate` on follow surfaces outside
/// this façade is banned.
///
/// State is the viewer's local follow OVERLAY (`username → follows`):
/// [setFollow] flips it SYNCHRONOUSLY — watching rows morph this frame,
/// never after a round-trip (D18/D19/D58) — then reconciles with the
/// repository. Failure rolls the overlay back and rethrows so callers
/// toast via `runAction`. Surfaces render
/// `overlay[username] ?? serverValue`.
///
/// DECLARED invalidation fan-out — follow/unfollow ⇒
///   · [followListProvider] (C12 lists, whole family),
///   · [publicProfileViewModelProvider] (C9 public headers),
///   · [profileViewModelProvider] (C9 own counts),
///   · [exploreViewModelProvider] and [exploreDesignersProvider] (C3 sections),
///   · [viewerFollowingSetProvider] (C10 rows),
///   · [homeFeedListProvider] and [storyTrayProvider] (D02: the
///     mounted Home branch must re-derive — new follows' posts and rings
///     appear without a restart).
/// The two-surface contract test pins this list; extending the fan-out
/// means extending the test.
///
/// keepAlive: the overlay is session truth and the Ref must not unmount
/// across the repository await.
final class FollowGraphControllerProvider
    extends $NotifierProvider<FollowGraphController, Map<String, bool>> {
  /// The MI-7 follow morph façade — optimistic by construction (the
  /// interaction audit's CLASS 1 + CLASS 2 locks): ONE mutation path into
  /// the social graph, and `ref.invalidate` on follow surfaces outside
  /// this façade is banned.
  ///
  /// State is the viewer's local follow OVERLAY (`username → follows`):
  /// [setFollow] flips it SYNCHRONOUSLY — watching rows morph this frame,
  /// never after a round-trip (D18/D19/D58) — then reconciles with the
  /// repository. Failure rolls the overlay back and rethrows so callers
  /// toast via `runAction`. Surfaces render
  /// `overlay[username] ?? serverValue`.
  ///
  /// DECLARED invalidation fan-out — follow/unfollow ⇒
  ///   · [followListProvider] (C12 lists, whole family),
  ///   · [publicProfileViewModelProvider] (C9 public headers),
  ///   · [profileViewModelProvider] (C9 own counts),
  ///   · [exploreViewModelProvider] and [exploreDesignersProvider] (C3 sections),
  ///   · [viewerFollowingSetProvider] (C10 rows),
  ///   · [homeFeedListProvider] and [storyTrayProvider] (D02: the
  ///     mounted Home branch must re-derive — new follows' posts and rings
  ///     appear without a restart).
  /// The two-surface contract test pins this list; extending the fan-out
  /// means extending the test.
  ///
  /// keepAlive: the overlay is session truth and the Ref must not unmount
  /// across the repository await.
  FollowGraphControllerProvider._()
    : super(
        from: null,
        argument: null,
        retry: null,
        name: r'followGraphControllerProvider',
        isAutoDispose: false,
        dependencies: null,
        $allTransitiveDependencies: null,
      );

  @override
  String debugGetCreateSourceHash() => _$followGraphControllerHash();

  @$internal
  @override
  FollowGraphController create() => FollowGraphController();

  /// {@macro riverpod.override_with_value}
  Override overrideWithValue(Map<String, bool> value) {
    return $ProviderOverride(
      origin: this,
      providerOverride: $SyncValueProvider<Map<String, bool>>(value),
    );
  }
}

String _$followGraphControllerHash() =>
    r'5fb8e1d84aa4fab2d956fd8511155e2d526c08a8';

/// The MI-7 follow morph façade — optimistic by construction (the
/// interaction audit's CLASS 1 + CLASS 2 locks): ONE mutation path into
/// the social graph, and `ref.invalidate` on follow surfaces outside
/// this façade is banned.
///
/// State is the viewer's local follow OVERLAY (`username → follows`):
/// [setFollow] flips it SYNCHRONOUSLY — watching rows morph this frame,
/// never after a round-trip (D18/D19/D58) — then reconciles with the
/// repository. Failure rolls the overlay back and rethrows so callers
/// toast via `runAction`. Surfaces render
/// `overlay[username] ?? serverValue`.
///
/// DECLARED invalidation fan-out — follow/unfollow ⇒
///   · [followListProvider] (C12 lists, whole family),
///   · [publicProfileViewModelProvider] (C9 public headers),
///   · [profileViewModelProvider] (C9 own counts),
///   · [exploreViewModelProvider] and [exploreDesignersProvider] (C3 sections),
///   · [viewerFollowingSetProvider] (C10 rows),
///   · [homeFeedListProvider] and [storyTrayProvider] (D02: the
///     mounted Home branch must re-derive — new follows' posts and rings
///     appear without a restart).
/// The two-surface contract test pins this list; extending the fan-out
/// means extending the test.
///
/// keepAlive: the overlay is session truth and the Ref must not unmount
/// across the repository await.

abstract class _$FollowGraphController extends $Notifier<Map<String, bool>> {
  Map<String, bool> build();
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<Map<String, bool>, Map<String, bool>>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<Map<String, bool>, Map<String, bool>>,
              Map<String, bool>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, build);
  }
}
