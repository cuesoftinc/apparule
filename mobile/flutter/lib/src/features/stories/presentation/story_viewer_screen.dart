import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:apparule/src/features/stories/presentation/story_player.dart';
import 'package:apparule/src/features/stories/presentation/story_providers.dart';
import 'package:apparule/src/features/stories/presentation/story_states.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Story Viewer` frames: [username]'s stories full screen on the
/// dark immersive ground, and a swipe sideways (or the end of the last item)
/// moves to the next person in the tray. Loading, Error and No Access are
/// the Figma states; an expired, followers-only or blocked story reads the
/// same.
class StoryViewerScreen extends ConsumerStatefulWidget {
  const StoryViewerScreen({required this.username, super.key});

  final String username;

  @override
  ConsumerState<StoryViewerScreen> createState() => _StoryViewerScreenState();
}

class _StoryViewerScreenState extends ConsumerState<StoryViewerScreen> {
  PageController? _pages;
  int _page = 0;

  @override
  void dispose() {
    _pages?.dispose();
    super.dispose();
  }

  void _close() {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      const HomeRoute().go(context);
    }
  }

  void _go(int page, int count) {
    if (page < 0) return;
    if (page >= count) {
      _close();
      return;
    }
    unawaited(
      _pages?.animateToPage(
        page,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tray = ref.watch(homeStoryTrayProvider).value ?? const [];
    final people = <String>[
      for (final e in tray)
        if (e.kind == StoryTrayKind.unseen || e.kind == StoryTrayKind.seen)
          e.username,
    ];
    if (!people.contains(widget.username)) {
      people
        ..clear()
        ..add(widget.username);
    }
    _pages ??= PageController(initialPage: people.indexOf(widget.username));
    if (_page == 0 && _pages!.initialPage != 0) _page = _pages!.initialPage;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: Colors.black,
      body: StoryGround(
        child: PageView.builder(
          controller: _pages,
          itemCount: people.length,
          onPageChanged: (i) => setState(() => _page = i),
          itemBuilder: (context, i) => _Person(
            username: people[i],
            active: i == _page,
            onClose: _close,
            onNext: () => _go(i + 1, people.length),
            onPrevious: () => _go(i - 1, people.length),
          ),
        ),
      ),
    );
  }
}

class _Person extends ConsumerWidget {
  const _Person({
    required this.username,
    required this.active,
    required this.onClose,
    required this.onNext,
    required this.onPrevious,
  });

  final String username;
  final bool active;
  final VoidCallback onClose;
  final VoidCallback onNext;
  final VoidCallback onPrevious;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final group = ref.watch(storyGroupProvider(username));
    return switch (group) {
      AsyncValue(:final value?) when value.items.isNotEmpty => StoryPlayer(
        key: ValueKey<String>(username),
        group: value,
        active: active,
        onClose: onClose,
        onNextPerson: onNext,
        onPreviousPerson: onPrevious,
      ),
      AsyncValue(value: != null) => _gone(),
      AsyncError(:final error) when isNotFound(error) || isNoAccess(error) =>
        _gone(),
      AsyncError() => StoryProblemView(
        title: l10n.storyLoadErrorTitle,
        body: l10n.storyLoadErrorBody,
        actionLabel: l10n.homeTryAgain,
        onAction: () => ref.invalidate(storyGroupProvider(username)),
        onClose: onClose,
      ),
      _ => const StoryLoadingView(),
    };
  }

  Widget _gone() => Builder(
    builder: (context) => StoryProblemView(
      gone: true,
      title: context.l10n.storyGoneTitle,
      body: context.l10n.storyGoneBody,
      actionLabel: context.l10n.storyBackHome,
      onAction: () => const HomeRoute().go(context),
      onClose: null,
    ),
  );
}
