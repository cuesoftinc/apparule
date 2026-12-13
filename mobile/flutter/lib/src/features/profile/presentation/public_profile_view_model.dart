import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/public_profile.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'public_profile_view_model.g.dart';

/// `/profile/{username}`: a family over the username; follow morphs route
/// through `FollowGraphController`, which invalidates this family. The
/// grids below the header load a page at a time on their own
/// (`profileTilesProvider`); saved looks stay viewer-private and are never
/// listed.
@riverpod
class PublicProfileViewModel extends _$PublicProfileViewModel {
  @override
  Future<PublicProfile> build(String username) =>
      ref.watch(postRepositoryProvider).publicProfile(username);
}
