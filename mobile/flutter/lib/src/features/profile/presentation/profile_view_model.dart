import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'profile_view_model.g.dart';

/// The own-profile header state: identity from the account repository, the
/// counts the server states (one source with the public profile), the
/// designer-side flag from the signed-in account. The grids below the header
/// load a page at a time on their own (`profileTilesProvider`).
@immutable
class OwnProfileState {
  const OwnProfileState({
    required this.profile,
    this.postsCount = 0,
    this.followersCount = 0,
    this.followingCount = 0,
    this.designerEnabled = false,
  });

  final Profile profile;
  final int postsCount;
  final int followersCount;
  final int followingCount;
  final bool designerEnabled;
}

/// The signed-in account's profile; null when signed out (the router
/// redirect owns that case).
@riverpod
class ProfileViewModel extends _$ProfileViewModel {
  @override
  Future<OwnProfileState?> build() async {
    final profile = await ref.watch(profileRepositoryProvider).me();
    if (profile == null) return null;
    final designer = (await ref.watch(
      signedInViewerProvider.future,
    )).isDesigner;
    final counts = await ref
        .watch(postRepositoryProvider)
        .publicProfile(profile.username);
    return OwnProfileState(
      profile: profile,
      postsCount: counts.postsCount,
      followersCount: counts.followersCount,
      followingCount: counts.followingCount,
      designerEnabled: designer,
    );
  }
}
