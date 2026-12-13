import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/domain/tag_suggestion.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'composer_view_model.g.dart';

/// What the C15 composer needs beyond its own local draft: the vault's
/// LATEST session id — the ref the snapshot-attach toggle (default ON)
/// stamps onto the published post — and the signed-in designer's display
/// name for the required alt-text default ("Outfit by {designer}",
/// design.md §5). An empty vault resolves a null ref: the toggle stays
/// interactive, the publish simply carries no snapshot.
typedef ComposerContext = ({
  String? latestSnapshotSessionId,
  String designerDisplayName,
});

/// C15's orchestration point — the one place the composer meets the
/// measurement and profile repositories (ViewModels orchestrate;
/// repositories never reference each other, mobile-implementation.md §3).
/// Post mutations themselves route through the `EngagementActions`
/// façade (CLASS 1), never from here.
@riverpod
Future<ComposerContext> composerContext(Ref ref) async {
  // vaultSessions is newest-first by contract — the head is the ref.
  final sessions = await ref
      .watch(measurementRepositoryProvider)
      .vaultSessions();
  final profile = await ref.watch(profileRepositoryProvider).me();
  return (
    latestSnapshotSessionId: sessions.isEmpty ? null : sessions.first.id,
    designerDisplayName: profile?.displayName ?? '',
  );
}

/// Where the composer's tag suggestion stands.
enum TagSuggestionStatus { idle, loading, ready }

/// The composer's category and tags (R120): the audience (one of Women, Men
/// or Unisex, or none yet) and the chosen tag words, as the poster sees
/// and edits them.
@immutable
class ComposerTagsState {
  const ComposerTagsState({
    this.status = TagSuggestionStatus.idle,
    this.audience,
    this.tags = const <String>[],
    this.vocabulary = TagVocabulary.standard,
  });

  final TagSuggestionStatus status;
  final PostAudience? audience;
  final List<String> tags;
  final TagVocabulary vocabulary;

  /// What a publish sends as `style_tags`: the audience word first, then the
  /// chosen tags.
  List<String> get styleTags => <String>[?audience?.word, ...tags];

  ComposerTagsState copyWith({
    TagSuggestionStatus? status,
    PostAudience? Function()? audience,
    List<String>? tags,
    TagVocabulary? vocabulary,
  }) => ComposerTagsState(
    status: status ?? this.status,
    audience: audience != null ? audience() : this.audience,
    tags: tags ?? this.tags,
    vocabulary: vocabulary ?? this.vocabulary,
  );
}

/// The composer's tag suggestion and the poster's edits to it. The photos
/// are suggested once each time the picked set changes, never per keystroke
/// of the caption; a suggestion that fails or answers nothing leaves the
/// poster the audience choice and the vocabulary, and never blocks the
/// publish. A choice the poster made (an audience, a tag added or removed)
/// outlives the next suggestion.
@riverpod
class ComposerTags extends _$ComposerTags {
  int _run = 0;
  bool _audienceChosen = false;
  final Set<String> _added = <String>{};
  final Set<String> _removed = <String>{};

  @override
  ComposerTagsState build() => const ComposerTagsState();

  /// Reads suggestions for [media] and [caption]; an empty [media] clears
  /// them. A later call supersedes one still in flight.
  Future<void> suggest({
    required List<PostMedia> media,
    required String caption,
  }) async {
    final run = ++_run;
    if (media.isEmpty) {
      _audienceChosen = false;
      _added.clear();
      _removed.clear();
      state = const ComposerTagsState();
      return;
    }
    state = state.copyWith(status: TagSuggestionStatus.loading);
    var suggestion = TagSuggestion.none;
    try {
      suggestion = await ref
          .read(postRepositoryProvider)
          .suggestTags(media: media, caption: caption);
    } on Object {
      // Never blocks the publish: the poster picks from the vocabulary.
    }
    if (run != _run || !ref.mounted) return;
    state = ComposerTagsState(
      status: TagSuggestionStatus.ready,
      audience: _audienceChosen ? state.audience : suggestion.audience,
      tags: <String>[
        for (final tag in state.tags)
          if (_added.contains(tag)) tag,
        for (final tag in suggestion.tags)
          if (!_removed.contains(tag) && !_added.contains(tag)) tag,
      ],
      vocabulary: suggestion.vocabulary,
    );
  }

  /// The poster's audience; the lit one again clears it, and the server
  /// tags the post afterwards.
  void setAudience(PostAudience? audience) {
    _audienceChosen = true;
    state = state.copyWith(
      audience: () => audience == state.audience ? null : audience,
    );
  }

  /// Drops a suggested or added tag.
  void removeTag(String tag) {
    _added.remove(tag);
    _removed.add(tag);
    state = state.copyWith(
      tags: <String>[
        for (final kept in state.tags)
          if (kept != tag) kept,
      ],
    );
  }

  /// Adds a word from the vocabulary.
  void addTag(String tag) {
    if (state.tags.contains(tag)) return;
    _removed.remove(tag);
    _added.add(tag);
    state = state.copyWith(tags: <String>[...state.tags, tag]);
  }
}
