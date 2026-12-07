import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/creator_layouts.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/processing_card.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/core/ui/toast.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/core/video/clip_preview.dart';
import 'package:apparule/src/features/reels/presentation/reel_creator_state.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';

/// The Reel posting screen (Figma `Reel Creator · Posting`): the poster, a
/// processing card that follows the file up and through the rules check, and
/// Done, because the person may leave while it finishes. Loading is the
/// check, Error the post that failed (Try Again). The same screen on every
/// window.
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
        if (!draft.draft.hasMedia) draft.draft = ReelDraft.sample();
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
          showAppToastOn(
            messenger,
            l10n.reelPostFailedToast,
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
    if (!context.windowClass.isCompact) {
      return _wide(context, post, draft);
    }
    if (post.phase == ReelPostPhase.gone) {
      return AppScreen(
        title: l10n.storyPostingTitle,
        backLabel: l10n.storyBackLabel,
        onBack: _back,
        body: Padding(
          padding: const EdgeInsets.only(top: 162),
          child: Align(
            alignment: Alignment.topCenter,
            child: StateMessage(
              kind: StateMessageKind.empty,
              icon: LucideIcons.lock,
              title: l10n.reelDesignersOnlyTitle,
              body: l10n.reelPostingGoneBody,
              actionLabel: l10n.storyBackHome,
              onAction: () => const HomeRoute().go(context),
            ),
          ),
        ),
      );
    }
    final image = draft.poster == null ? null : seedMediaImage(draft.poster!);
    final action = Button(
      label: failed ? l10n.homeTryAgain : l10n.storyPostDone,
      kind: failed ? ButtonKind.primary : ButtonKind.secondary,
      expand: true,
      onPressed: failed
          ? () => unawaited(ref.read(reelPostProvider.notifier).start())
          : _leave,
    );
    return AppScreen(
      title: l10n.storyPostingTitle,
      backLabel: l10n.storyBackLabel,
      onBack: _back,
      actions: <Widget>[action],
      body: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 40, 16, 0),
        child: Column(
          children: <Widget>[
            Center(
              child: draft.poster == null && draft.video != null
                  ? ClipRRect(
                      borderRadius: BorderRadius.circular(context.appRadii.sm),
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
            ProcessingCard(
              stage: failed
                  ? ProcessingStage.failed
                  : (post.phase == ReelPostPhase.checking
                        ? ProcessingStage.checking
                        : ProcessingStage.uploading),
              title: l10n.reelPostingCardTitle,
              detail: failed
                  ? l10n.reelPostFailedCard
                  : (post.phase == ReelPostPhase.checking
                        ? l10n.storyChecking
                        : l10n.storyUploading((post.fraction * 100).round())),
              image: image,
              progress: post.phase == ReelPostPhase.checking
                  ? 1
                  : post.fraction,
              retryLabel: l10n.homeTryAgain,
              onRetry: () =>
                  unawaited(ref.read(reelPostProvider.notifier).start()),
              onCancel: failed ? null : _back,
              cancelLabel: l10n.storyPostCancel,
            ),
            const SizedBox(height: AppSpaceTokens.s16),
            Text(
              failed ? l10n.reelPostFailedNote : l10n.storyPostNote,
              textAlign: TextAlign.center,
              style: type.caption.copyWith(
                color: failed ? colors.stateDanger : colors.textSecondary,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The posting step on a medium or expanded window (C84): the Reel's
  /// poster whole beside or above the progress, never a phone column.
  Widget _wide(BuildContext context, ReelPostState post, ReelDraft draft) {
    final l10n = context.l10n;
    final colors = context.appColors;
    final type = context.appType;
    final failed = post.phase == ReelPostPhase.failed;
    final image = draft.poster == null ? null : seedMediaImage(draft.poster!);
    final header = AppHeader(
      title: l10n.storyPostingTitle,
      backLabel: l10n.storyBackLabel,
      onBack: _back,
    );
    final preview = CreatorPreview(
      image: image,
      child: draft.poster == null && draft.video != null
          ? ClipPreview(path: draft.video!)
          : null,
    );
    if (post.phase == ReelPostPhase.gone) {
      return CreatorFormPage(
        header: header,
        preview: preview,
        primary: <Widget>[
          const SizedBox(height: AppSpaceTokens.s24),
          StateMessage(
            kind: StateMessageKind.empty,
            icon: LucideIcons.lock,
            title: l10n.reelDesignersOnlyTitle,
            body: l10n.reelPostingGoneBody,
            actionLabel: l10n.storyBackHome,
            onAction: () => const HomeRoute().go(context),
          ),
        ],
      );
    }
    return CreatorFormPage(
      header: header,
      preview: preview,
      primary: <Widget>[
        ProcessingCard(
          stage: failed
              ? ProcessingStage.failed
              : (post.phase == ReelPostPhase.checking
                    ? ProcessingStage.checking
                    : ProcessingStage.uploading),
          title: l10n.reelPostingCardTitle,
          detail: failed
              ? l10n.reelPostFailedCard
              : (post.phase == ReelPostPhase.checking
                    ? l10n.storyChecking
                    : l10n.storyUploading((post.fraction * 100).round())),
          image: image,
          progress: post.phase == ReelPostPhase.checking ? 1 : post.fraction,
          retryLabel: l10n.homeTryAgain,
          onRetry: () => unawaited(ref.read(reelPostProvider.notifier).start()),
          onCancel: failed ? null : _back,
          cancelLabel: l10n.storyPostCancel,
        ),
      ],
      footnote: Text(
        failed ? l10n.reelPostFailedNote : l10n.storyPostNote,
        style: type.caption.copyWith(
          color: failed ? colors.stateDanger : colors.textSecondary,
        ),
      ),
      actions: Button(
        label: failed ? l10n.homeTryAgain : l10n.storyPostDone,
        kind: failed ? ButtonKind.primary : ButtonKind.secondary,
        expand: true,
        onPressed: failed
            ? () => unawaited(ref.read(reelPostProvider.notifier).start())
            : _leave,
      ),
    );
  }
}
