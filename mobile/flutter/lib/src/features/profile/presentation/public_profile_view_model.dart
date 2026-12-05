import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/domain/public_profile.dart';
import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'public_profile_view_model.freezed.dart';
part 'public_profile_view_model.g.dart';

/// The `/profile/{username}` view state: the header block and the
/// looks list. Saved looks stay viewer-private and are never listed.
@freezed
abstract class PublicProfileState with _$PublicProfileState {
  const PublicProfileState._();

  const factory PublicProfileState({
    required PublicProfile profile,
    @Default(<Post>[]) List<Post> posts,
  }) = _PublicProfileState;

  /// The shortest turnaround across the designer's looks, for "Ready in N
  /// days"; null when no look states one.
  int? get leadDays {
    final days = <int>[
      for (final post in posts)
        if (post.turnaroundDays > 0) post.turnaroundDays,
    ];
    return days.isEmpty ? null : days.reduce((a, b) => a < b ? a : b);
  }
}

/// `/profile/{username}`: a family over the username; follow morphs route
/// through `FollowGraphController`, which invalidates this family.
@riverpod
class PublicProfileViewModel extends _$PublicProfileViewModel {
  @override
  Future<PublicProfileState> build(String username) async {
    final repository = ref.watch(postRepositoryProvider);
    final profile = await repository.publicProfile(username);
    return PublicProfileState(
      profile: profile,
      posts: await repository.postsBy(username),
    );
  }
}
