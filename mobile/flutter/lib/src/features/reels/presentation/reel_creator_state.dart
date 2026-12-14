import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/upload_failure.dart';
import 'package:apparule/src/features/earnings/presentation/earnings_view_model.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/profile/presentation/profile_tiles.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:apparule/src/features/reels/data/reel_repository.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The Reel being made, from the recording to the post: the poster still,
/// the clip, the kept part, the cover, the caption and the tagged look.
@immutable
class ReelDraft {
  const ReelDraft({
    this.poster,
    this.video,
    this.clip = const Duration(seconds: 20),
    this.start = 0,
    this.end = 1,
    this.cover = 0,
    this.coverChosen = false,
    this.coverPicture,
    this.caption = '',
    this.look,
    this.checkFailed = false,
  });

  /// The poster still: the shot taken at the end of the recording, or the
  /// picture picked from the gallery.
  final String? poster;

  /// The recorded or picked clip file; null for a still-only draft.
  final String? video;
  final Duration clip;

  /// The kept part as fractions of [clip].
  final double start;
  final double end;
  final int cover;

  /// A cover tile was tapped; before that the post takes the default still.
  final bool coverChosen;

  /// A picture the person uploaded as the cover, in place of a frame.
  final String? coverPicture;
  final String caption;
  final Post? look;

  /// The last post was refused or never reached the check.
  final bool checkFailed;

  bool get hasMedia => poster != null || video != null;

  /// What the post needs before it can go up: the media and a caption (the
  /// API takes 1 to 500 characters).
  bool get canPost => hasMedia && caption.trim().isNotEmpty;

  Duration get kept =>
      Duration(milliseconds: (clip.inMilliseconds * (end - start)).round());

  /// Cover frames offered on the details screen.
  static const int coverFrames = 4;

  /// What the upload service is told: the kept part when the handles moved,
  /// the cover picture or the chosen frame (the middle of its quarter of the
  /// kept part); null when the person left both as recorded.
  ClipChoices? get choices {
    final trimmed = start > 0.005 || end < 0.995;
    if (!trimmed && !coverChosen && coverPicture == null) return null;
    Duration at(double fraction) =>
        Duration(milliseconds: (clip.inMilliseconds * fraction).round());
    return ClipChoices(
      start: trimmed ? at(start) : null,
      end: trimmed ? at(end) : null,
      coverAt: coverPicture == null && coverChosen
          ? Duration(
              milliseconds: (kept.inMilliseconds * (cover + 0.5) / coverFrames)
                  .round(),
            )
          : null,
      coverPath: coverPicture,
    );
  }

  ReelDraft copyWith({
    String? poster,
    String? video,
    Duration? clip,
    double? start,
    double? end,
    int? cover,
    bool? coverChosen,
    String? coverPicture,
    bool clearCoverPicture = false,
    String? caption,
    Post? look,
    bool? checkFailed,
  }) => ReelDraft(
    poster: poster ?? this.poster,
    video: video ?? this.video,
    clip: clip ?? this.clip,
    start: start ?? this.start,
    end: end ?? this.end,
    cover: cover ?? this.cover,
    coverChosen: coverChosen ?? this.coverChosen,
    coverPicture: clearCoverPicture ? null : coverPicture ?? this.coverPicture,
    caption: caption ?? this.caption,
    look: look ?? this.look,
    checkFailed: checkFailed ?? this.checkFailed,
  );
}

class ReelDraftNotifier extends Notifier<ReelDraft> {
  @override
  ReelDraft build() => const ReelDraft();

  ReelDraft get draft => state;

  set draft(ReelDraft value) => state = value;
}

final reelDraftProvider = NotifierProvider<ReelDraftNotifier, ReelDraft>(
  ReelDraftNotifier.new,
);

/// The looks the signed-in designer can tag a Reel with: their own posts
/// that carry a price. The account is the one `GET /me` names.
final FutureProvider<List<Post>> reelLookOptionsProvider =
    FutureProvider.autoDispose<List<Post>>((ref) async {
      final status = await ref.watch(designerStatusProvider.future);
      final username = status.username;
      if (!status.enabled || username == null) return const <Post>[];
      final posts = await ref.watch(postRepositoryProvider).postsBy(username);
      return <Post>[
        for (final post in posts)
          if (post.basePriceCents != null) post,
      ];
    });

enum ReelPostPhase { idle, uploading, starting, checking, failed, gone, done }

@immutable
class ReelPostState {
  const ReelPostState({
    this.phase = ReelPostPhase.idle,
    this.fraction = 0,
    this.limitHit = false,
    this.failure,
  });

  final ReelPostPhase phase;
  final double fraction;
  final bool limitHit;

  /// Why the post failed, read the way every upload reads it; set while
  /// [phase] is failed.
  final UploadFailure? failure;
}

/// Posts the draft and follows it, so the posting screen can be left while
/// the Reel goes up.
class ReelPostController extends Notifier<ReelPostState> {
  int _run = 0;

  @override
  ReelPostState build() => const ReelPostState();

  Future<void> start() async {
    final draft = ref.read(reelDraftProvider);
    if (!draft.canPost) return;
    final repo = ref.read(reelRepositoryProvider);
    final run = ++_run;
    state = const ReelPostState(phase: ReelPostPhase.uploading);
    try {
      final reel = await repo.post(
        posterAsset: draft.poster,
        videoPath: draft.video,
        duration: draft.kept,
        caption: draft.caption.trim(),
        look: draft.look,
        choices: draft.choices,
        onStage: (stage, fraction) {
          if (run != _run) return;
          state = ReelPostState(
            phase: switch (stage) {
              ReelPostStage.uploading => ReelPostPhase.uploading,
              ReelPostStage.safetyStarting => ReelPostPhase.starting,
              ReelPostStage.checking => ReelPostPhase.checking,
            },
            fraction: fraction ?? state.fraction,
          );
        },
      );
      if (run != _run) {
        await repo.delete(reel.id);
        return;
      }
      ref.invalidate(profileTilesProvider);
      state = const ReelPostState(phase: ReelPostPhase.done);
    } on Object catch (error) {
      if (run != _run) return;
      // An upload's 429 (uploads paused) arrives as an UploadFailure, so it
      // reads as a failure with the server's sentence, never as Gone.
      final gone = isNoAccess(error) || isRateLimited(error);
      state = ReelPostState(
        phase: gone ? ReelPostPhase.gone : ReelPostPhase.failed,
        limitHit: isRateLimited(error),
        failure: gone ? null : uploadFailureOf(error),
      );
    }
  }

  /// Drops the running post: if it still lands it is deleted.
  void cancel() {
    _run++;
    state = const ReelPostState();
  }
}

final reelPostProvider = NotifierProvider<ReelPostController, ReelPostState>(
  ReelPostController.new,
);
