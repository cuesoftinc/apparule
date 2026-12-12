// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'public_profile_view_model.dart';

// **************************************************************************
// RiverpodGenerator
// **************************************************************************

// GENERATED CODE - DO NOT MODIFY BY HAND
// ignore_for_file: type=lint, type=warning
/// `/profile/{username}`: a family over the username; follow morphs route
/// through `FollowGraphController`, which invalidates this family. The
/// grids below the header load a page at a time on their own
/// (`profileTilesProvider`); saved looks stay viewer-private and are never
/// listed.

@ProviderFor(PublicProfileViewModel)
final publicProfileViewModelProvider = PublicProfileViewModelFamily._();

/// `/profile/{username}`: a family over the username; follow morphs route
/// through `FollowGraphController`, which invalidates this family. The
/// grids below the header load a page at a time on their own
/// (`profileTilesProvider`); saved looks stay viewer-private and are never
/// listed.
final class PublicProfileViewModelProvider
    extends $AsyncNotifierProvider<PublicProfileViewModel, PublicProfile> {
  /// `/profile/{username}`: a family over the username; follow morphs route
  /// through `FollowGraphController`, which invalidates this family. The
  /// grids below the header load a page at a time on their own
  /// (`profileTilesProvider`); saved looks stay viewer-private and are never
  /// listed.
  PublicProfileViewModelProvider._({
    required PublicProfileViewModelFamily super.from,
    required String super.argument,
  }) : super(
         retry: null,
         name: r'publicProfileViewModelProvider',
         isAutoDispose: true,
         dependencies: null,
         $allTransitiveDependencies: null,
       );

  @override
  String debugGetCreateSourceHash() => _$publicProfileViewModelHash();

  @override
  String toString() {
    return r'publicProfileViewModelProvider'
        ''
        '($argument)';
  }

  @$internal
  @override
  PublicProfileViewModel create() => PublicProfileViewModel();

  @override
  bool operator ==(Object other) {
    return other is PublicProfileViewModelProvider &&
        other.argument == argument;
  }

  @override
  int get hashCode {
    return argument.hashCode;
  }
}

String _$publicProfileViewModelHash() =>
    r'43e2423e8e7a3e5be923cb61dc1f9d7ddc818248';

/// `/profile/{username}`: a family over the username; follow morphs route
/// through `FollowGraphController`, which invalidates this family. The
/// grids below the header load a page at a time on their own
/// (`profileTilesProvider`); saved looks stay viewer-private and are never
/// listed.

final class PublicProfileViewModelFamily extends $Family
    with
        $ClassFamilyOverride<
          PublicProfileViewModel,
          AsyncValue<PublicProfile>,
          PublicProfile,
          FutureOr<PublicProfile>,
          String
        > {
  PublicProfileViewModelFamily._()
    : super(
        retry: null,
        name: r'publicProfileViewModelProvider',
        dependencies: null,
        $allTransitiveDependencies: null,
        isAutoDispose: true,
      );

  /// `/profile/{username}`: a family over the username; follow morphs route
  /// through `FollowGraphController`, which invalidates this family. The
  /// grids below the header load a page at a time on their own
  /// (`profileTilesProvider`); saved looks stay viewer-private and are never
  /// listed.

  PublicProfileViewModelProvider call(String username) =>
      PublicProfileViewModelProvider._(argument: username, from: this);

  @override
  String toString() => r'publicProfileViewModelProvider';
}

/// `/profile/{username}`: a family over the username; follow morphs route
/// through `FollowGraphController`, which invalidates this family. The
/// grids below the header load a page at a time on their own
/// (`profileTilesProvider`); saved looks stay viewer-private and are never
/// listed.

abstract class _$PublicProfileViewModel extends $AsyncNotifier<PublicProfile> {
  late final _$args = ref.$arg as String;
  String get username => _$args;

  FutureOr<PublicProfile> build(String username);
  @$mustCallSuper
  @override
  WhenComplete runBuild() {
    final ref = this.ref as $Ref<AsyncValue<PublicProfile>, PublicProfile>;
    final element =
        ref.element
            as $ClassProviderElement<
              AnyNotifier<AsyncValue<PublicProfile>, PublicProfile>,
              AsyncValue<PublicProfile>,
              Object?,
              Object?
            >;
    return element.handleCreate(ref, () => build(_$args));
  }
}
