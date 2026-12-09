import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'profile_view_model.freezed.dart';
part 'profile_view_model.g.dart';

/// The own-profile view state: identity from the account repository,
/// counts off the lists the four tabs show (one source, so a count and its
/// grid never disagree), the designer-side flag from the signed-in
/// account. Looks: a designer's published looks, a shopper's saved looks.
@freezed
abstract class OwnProfileState with _$OwnProfileState {
  const factory OwnProfileState({
    required Profile profile,
    @Default(0) int followersCount,
    @Default(0) int followingCount,
    @Default(false) bool designerEnabled,
    @Default(<Post>[]) List<Post> looks,
  }) = _OwnProfileState;
}

/// The signed-in account's profile; null when signed out (the router
/// redirect owns that case).
@riverpod
class ProfileViewModel extends _$ProfileViewModel {
  @override
  Future<OwnProfileState?> build() async {
    final profile = await ref.watch(profileRepositoryProvider).me();
    if (profile == null) return null;
    final posts = ref.watch(postRepositoryProvider);
    final designer = (await ref.watch(
      signedInViewerProvider.future,
    )).isDesigner;
    final followers = await posts.followersOf(profile.username);
    final following = await posts.followingOf(profile.username);
    final looks = designer
        ? await posts.postsBy(profile.username)
        : await posts.savedPosts();
    return OwnProfileState(
      profile: profile,
      followersCount: followers.length,
      followingCount: following.length,
      designerEnabled: designer,
      looks: looks,
    );
  }
}
