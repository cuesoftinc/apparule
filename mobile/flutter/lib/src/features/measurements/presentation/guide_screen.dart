import 'dart:async';

import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/theme/tokens/layout_tokens.dart';
import 'package:apparule/src/core/theme/tokens/spacing_tokens.dart';
import 'package:apparule/src/core/ui/adaptive/media_page.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_screen.dart';
import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/guide_page.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/page_dots.dart';
import 'package:apparule/src/core/ui/scroll_inset.dart';
import 'package:apparule/src/features/clients/data/client_book_repository.dart';
import 'package:apparule/src/features/measurements/data/capture_guide_flag.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// One guide step's copy — title + bullets from the ARB (re-keyed to the
/// canvas strings, the canon) over the GuidePage set's `step` axis.
typedef _GuideStepData = ({GuideStep step, String title, List<String> bullets});

/// C6's instructional guide (mobile-implementation.md §10; M-8/M-10
/// canvas-first frames 529:2441/2477/8935/8975 + 540:9172): five
/// GuidePage steps — intro · get ready · phone setup · front pose · side
/// pose — through ONE parameterized widget, replacing the 2023 navy
/// photo art with token-bound Capture Kit vectors. First entry pages
/// through all steps; once completed (persisted flag) the ➕ entry skips
/// straight to capture and re-entered guides grow a Skip (529:9015).
class CaptureGuideScreen extends ConsumerStatefulWidget {
  const CaptureGuideScreen({super.key});

  @override
  ConsumerState<CaptureGuideScreen> createState() => _CaptureGuideScreenState();
}

class _CaptureGuideScreenState extends ConsumerState<CaptureGuideScreen> {
  final PageController _pageController = PageController();
  int _currentIndex = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  /// The five canvas steps (GuidePage set 526:33, pose split 2026-07-22).
  /// A designer capturing for a client reads the same steps naming the client.
  List<_GuideStepData> _steps(BuildContext context, String? client) {
    final l10n = context.l10n;
    String pick(String own, String Function(String) named) =>
        client == null ? own : named(client);
    return <_GuideStepData>[
      (
        step: GuideStep.intro,
        title: l10n.guideStep1Title,
        bullets: <String>[
          pick(l10n.guideStep1Body1, l10n.clientGuideStep1Body1),
        ],
      ),
      (
        step: GuideStep.ready,
        title: l10n.guideStep2Title,
        bullets: <String>[
          pick(l10n.guideStep2Body1, l10n.clientGuideStep2Body1),
          l10n.guideStep2Body2,
          // The upload gate refuses a measurement photo that shows nudity.
          pick(l10n.guideStep2Body3, l10n.clientGuideStep2Body3),
        ],
      ),
      (
        step: GuideStep.setup,
        title: client == null
            ? l10n.guideStep3Title
            : l10n.clientGuideStep3Title,
        bullets: <String>[
          pick(l10n.guideStep3Body1, l10n.clientGuideStep3Body1),
          pick(l10n.guideStep3Body4, l10n.clientGuideStep3Body4),
          l10n.guideStep3Body2,
          // The lighting bullet — NEW canvas copy teaching the
          // poor_lighting/blurry QC checks up front.
          pick(l10n.guideStep3Body3, l10n.clientGuideStep3Body3),
        ],
      ),
      (
        step: GuideStep.poseFront,
        title: l10n.guideStep4Title,
        bullets: <String>[
          pick(l10n.guideStep4Body1, l10n.clientGuideStep4Body1),
          pick(l10n.guideStep4Body2, (_) => l10n.clientGuideStep4Body2),
        ],
      ),
      (
        step: GuideStep.poseSide,
        title: l10n.guideStep5Title,
        bullets: <String>[
          pick(l10n.guideStep5Body1, l10n.clientGuideStep5Body1),
          pick(l10n.guideStep5Body2, l10n.clientGuideStep5Body2),
        ],
      ),
    ];
  }

  Future<void> _finish() async {
    await ref.read(captureGuideFlagProvider.notifier).markCompleted();
    if (!mounted) return;
    // Opened from the viewfinder's Help: go back to it. From the launcher
    // there is no viewfinder yet, so the guide is replaced by one.
    final open = GoRouter.of(
      context,
    ).routerDelegate.currentConfiguration.matches;
    if (open.any((m) => m.matchedLocation == const CaptureRoute().location)) {
      context.pop();
    } else {
      const CaptureRoute().pushReplacement(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final colors = theme.extension<AppColors>()!;
    final motion = theme.extension<AppMotion>()!;

    final steps = _steps(context, ref.watch(clientTargetProvider)?.firstName);
    final lastPage = _currentIndex == steps.length - 1;
    // Skippable only on a REVISIT (529:9015 — persisted-flag re-entry).
    final seenBefore = ref.watch(captureGuideFlagProvider).value ?? false;

    void onBack() {
      if (context.canPop()) {
        context.pop();
      } else {
        const HomeRoute().go(context);
      }
    }

    final header = AppHeader(
      title: l10n.guideTitle,
      onBack: onBack,
      backLabel: l10n.captureBack,
      trailing: seenBefore
          ? AppHeaderAction(label: l10n.guideSkip, onPressed: _finish)
          : null,
    );
    void next() => unawaited(
      _pageController.nextPage(
        duration: motion.base,
        curve: motion.standardEasing,
      ),
    );
    final dots = Semantics(
      label: l10n.guidePageLabel(_currentIndex + 1, steps.length),
      // The dots are presentational; the label carries the position.
      excludeSemantics: true,
      child: AppPageDots(page: _currentIndex + 1, count: steps.length),
    );

    if (!context.windowClass.isCompact) {
      // C84: each step's illustration across the width (portrait) or down
      // the left (landscape), its copy at a readable measure, the dots and
      // Next still while the steps swipe.
      return Scaffold(
        backgroundColor: colors.bgGround,
        body: SafeArea(
          child: AdaptiveMediaPage(
            ground: colors.bgGround,
            controller: _pageController,
            itemCount: steps.length,
            onPageChanged: (index) => setState(() => _currentIndex = index),
            actionsPlacement: MediaPageActions.atEnd,
            portraitMediaShare: 0.5,
            topRow: header,
            mediaBuilder: (context, index) => ColoredBox(
              color: colors.bgRaised,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(AppSpaceTokens.s32),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: GuideIllustration.maxWidth,
                    ),
                    child: GuideIllustration(step: steps[index].step),
                  ),
                ),
              ),
            ),
            copyBuilder: (context, index) => GuideCopy(
              title: steps[index].title,
              bullets: steps[index].bullets,
            ),
            progress: dots,
            actions: Button(
              label: lastPage ? l10n.guideStartCapture : l10n.guideNext,
              expand: true,
              onPressed: lastPage ? _finish : next,
            ),
          ),
        ),
      );
    }

    // The header and Skip, the pages and their dots; Next ends each page.
    return AppScreen(
      title: l10n.guideTitle,
      onBack: onBack,
      backLabel: l10n.captureBack,
      headerAction: seenBefore
          ? AppHeaderAction(label: l10n.guideSkip, onPressed: _finish)
          : null,
      hideHeaderOnScroll: false,
      actions: <Widget>[
        Button(
          label: lastPage ? l10n.guideStartCapture : l10n.guideNext,
          expand: true,
          onPressed: lastPage ? _finish : next,
        ),
      ],
      actionPlacement: AppActionPlacement.endOfContent,
      body: Column(
        children: <Widget>[
          Expanded(
            child: PageView.builder(
              controller: _pageController,
              itemCount: steps.length,
              onPageChanged: (index) => setState(() => _currentIndex = index),
              itemBuilder: (context, index) {
                final step = steps[index];
                return SingleChildScrollView(
                  padding: const EdgeInsets.all(AppLayoutTokens.pageMargin),
                  child: Column(
                    children: <Widget>[
                      GuidePage(
                        step: step.step,
                        title: step.title,
                        bullets: step.bullets,
                      ),
                      const AppScreenTail(),
                    ],
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.only(bottom: AppLayoutTokens.itemGap),
            child: dots,
          ),
        ],
      ),
    );
  }
}
