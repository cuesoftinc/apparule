import 'dart:async';

import 'package:apparule/src/core/data/upload_failure.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/posting_page.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/processing_card.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/ui/upload_failure_text.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/core/video/clip_preview.dart';
import 'package:apparule/src/features/reels/presentation/reel_creator_state.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The Reel posting screen (Figma `Reel Creator · Posting`): the poster, a
/// processing card that follows the file up and through the rules check, and
/// Done, because the person may leave while it finishes. Loading is the
/// check, Error the post that failed: the reason the upload gives (the
/// gate's own sentence for a refusal, the offline note only when no answer
/// came), with Try Again only where sending again can work and Choose
/// Another where the file itself cannot go. On an iPad window the
/// poster fills the media side and the card stands beside or under it (C84).
class ReelPostingScreen extends StatelessWidget {
  const ReelPostingScreen({super.key});

  @override
  Widget build(BuildContext context) => const _ReelPosting();
}

class _ReelPosting extends ConsumerStatefulWidget {
  const _ReelPosting();

  @override
  ConsumerState<_ReelPosting> createState() => _ReelPostingState();
}

class _ReelPostingState extends ConsumerState<_ReelPosting> {
  @override
  void initState() {
    super.initState();
    final draft = ref.read(reelDraftProvider.notifier);
    final post = ref.read(reelPostProvider.notifier);
    unawaited(
      Future<void>.microtask(() async {
        if (!mounted) return;
        // Opened with nothing to post: back to the camera to record or
        // pick, or to the details for the caption.
        if (!draft.draft.canPost &&
            ref.read(reelPostProvider).phase == ReelPostPhase.idle) {
          if (draft.draft.hasMedia) {
            const ReelDetailsRoute().go(context);
          } else {
            const ReelRecordRoute().go(context);
          }
          return;
        }
        if (ref.read(reelPostProvider).phase == ReelPostPhase.idle) {
          await post.start();
        }
      }),
    );
  }

  void _back() {
    ref.read(reelPostProvider.notifier).cancel();
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      const HomeRoute().go(context);
    }
  }

  /// Leaves while the Reel still goes up: a toast tells how it ended.
  void _leave() {
    final container = ProviderScope.containerOf(context);
    final messenger = ScaffoldMessenger.of(context);
    final l10n = context.l10n;
    final phase = ref.read(reelPostProvider).phase;
    if (phase != ReelPostPhase.done && phase != ReelPostPhase.failed) {
      late final ProviderSubscription<ReelPostState> sub;
      sub = container.listen<ReelPostState>(reelPostProvider, (_, next) {
        if (next.phase == ReelPostPhase.done) {
          showAppToastOn(
            messenger,
            l10n.reelPostedToast,
            kind: ToastKind.success,
          );
        } else if (next.phase == ReelPostPhase.failed ||
            next.phase == ReelPostPhase.gone) {
          final failure = next.failure;
          showAppToastOn(
            messenger,
            failure == null || failure.kind == UploadFailureKind.unknown
                ? l10n.reelPostFailedToast
                : uploadFailureText(l10n, failure),
            kind: ToastKind.error,
          );
        } else {
          return;
        }
        sub.close();
      });
    }
    const HomeRoute().go(context);
  }

  /// The file can never go as it is: back to the camera to record or pick
  /// another, the caption kept.
  void _chooseAnother() {
    ref.read(reelPostProvider.notifier).cancel();
    const ReelRecordRoute().go(context);
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    ref.listen<ReelPostState>(reelPostProvider, (previous, next) {
      if (next.phase == ReelPostPhase.done && mounted) {
        const HomeRoute().go(context);
      }
    });
    final post = ref.watch(reelPostProvider);
    final draft = ref.watch(reelDraftProvider);
    final failed = post.phase == ReelPostPhase.failed;
    final failure = post.failure;
    final retry = failed && (failure?.canRetry ?? true);
    final another =
        failed && failure != null && uploadNeedsAnotherFile(failure);
    final compact = context.windowClass.isCompact;
    if (post.phase == ReelPostPhase.gone) {
      final gone = StateMessage(
        kind: StateMessageKind.empty,
        icon: AppIcons.lock,
        title: l10n.reelDesignersOnlyTitle,
        body: l10n.reelPostingGoneBody,
        actionLabel: l10n.storyBackHome,
        onAction: () => const HomeRoute().go(context),
      );
      if (!compact) {
        return AdaptivePostingState(
          title: l10n.storyPostingTitle,
          backLabel: l10n.storyBackLabel,
          onBack: _back,
          child: gone,
        );
      }
      return AppScreen(
        title: l10n.storyPostingTitle,
        backLabel: l10n.storyBackLabel,
        onBack: _back,
        body: Padding(
          padding: const EdgeInsets.only(top: 162),
          child: Align(alignment: Alignment.topCenter, child: gone),
        ),
      );
    }
    final image = draft.poster == null
        ? null
        : seedMediaImage(draft.poster!, width: ImageWidth.card);
    final clipOnly = draft.poster == null && draft.video != null;
    final action = Button(
      label: retry
          ? l10n.homeTryAgain
          : another
          ? l10n.uploadChooseAnother
          : l10n.storyPostDone,
      kind: retry || another ? ButtonKind.primary : ButtonKind.secondary,
      expand: true,
      onPressed: retry
          ? () => unawaited(ref.read(reelPostProvider.notifier).start())
          : another
          ? _chooseAnother
          : _leave,
    );
    final card = ProcessingCard(
      stage: failed
          ? ProcessingStage.failed
          : switch (post.phase) {
              ReelPostPhase.starting ||
              ReelPostPhase.checking => ProcessingStage.checking,
              _ => ProcessingStage.uploading,
            },
      title: l10n.reelPostingCardTitle,
      detail: failed
          ? l10n.uploadNotPostedCard
          : switch (post.phase) {
              ReelPostPhase.starting => l10n.uploadSafetyStarting,
              ReelPostPhase.checking => l10n.storyChecking,
              _ => l10n.storyUploading((post.fraction * 100).round()),
            },
      image: image,
      progress:
          post.phase == ReelPostPhase.checking ||
              post.phase == ReelPostPhase.starting
          ? 1
          : post.fraction,
      retryLabel: l10n.homeTryAgain,
      onRetry: retry
          ? () => unawaited(ref.read(reelPostProvider.notifier).start())
          : null,
      onCancel: failed ? null : _back,
      cancelLabel: l10n.storyPostCancel,
    );
    Widget note(TextAlign align) => Text(
      !failed
          ? l10n.storyPostNote
          : failure?.kind == UploadFailureKind.offline
          ? l10n.reelPostFailedNote
          : uploadFailureText(
              l10n,
              failure ?? UploadFailure(UploadFailureKind.unknown),
            ),
      textAlign: align,
      style: type.caption.copyWith(
        color: failed ? colors.stateDanger : colors.textSecondary,
      ),
    );
    if (!compact) {
      return AdaptivePostingPage(
        title: l10n.storyPostingTitle,
        backLabel: l10n.storyBackLabel,
        onBack: _back,
        media: clipOnly
            ? ClipPreview(path: draft.video!)
            : image == null
            ? const SizedBox.shrink()
            : Image(
                image: image,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
              ),
        card: card,
        note: note(TextAlign.start),
        action: action,
      );
    }
    return AppScreen(
      title: l10n.storyPostingTitle,
      backLabel: l10n.storyBackLabel,
      onBack: _back,
      actions: <Widget>[action],
      actionPlacement: AppActionPlacement.endOfContent,
      body: Builder(
        builder: (context) => SingleChildScrollView(
          padding: appScrollPadding(
            context,
            const EdgeInsets.fromLTRB(
              AppSpaceTokens.s16,
              AppSpaceTokens.s40,
              AppSpaceTokens.s16,
              0,
            ),
          ),
          child: Column(
            children: <Widget>[
              Center(
                child: clipOnly
                    ? ClipRRect(
                        borderRadius: BorderRadius.circular(
                          context.appRadii.sm,
                        ),
                        child: SizedBox(
                          width: 118,
                          height: 148,
                          child: ClipPreview(path: draft.video!),
                        ),
                      )
                    : AppPhoto(
                        image: image,
                        width: 118,
                        height: 148,
                        radius: context.appRadii.sm,
                      ),
              ),
              const SizedBox(height: AppSpaceTokens.s24),
              card,
              const SizedBox(height: AppSpaceTokens.s16),
              note(TextAlign.center),
              const AppScreenTail(),
            ],
          ),
        ),
      ),
    );
  }
}
