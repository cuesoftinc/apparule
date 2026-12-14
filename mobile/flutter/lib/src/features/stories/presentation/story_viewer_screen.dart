import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/not_found.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/ui/media_overlay.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/core/utils/seed_media.dart';
import 'package:apparule/src/features/feed/presentation/home_feed_list_view_model.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:apparule/src/features/stories/presentation/story_ad_page.dart';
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
  const StoryViewerScreen({
    required this.username,
    this.own = false,
    super.key,
  });

  final String username;

  /// Your own story leads the pages on a medium or expanded window, the
  /// tray's people beside it; [username] is ignored.
  final bool own;

  /// The page key of your own story among the people.
  static const String ownKey = '';

  @override
  ConsumerState<StoryViewerScreen> createState() => _StoryViewerScreenState();
}

class _StoryViewerScreenState extends ConsumerState<StoryViewerScreen> {
  PageController? _pages;
  int _page = 0;

  /// How many people the pages were last built for.
  int _count = 0;

  /// True once the viewer has moved to another person.
  bool _moved = false;

  /// Each person's player keeps its state (item, progress, reply, mute)
  /// when the window crosses 600 and the page changes shape.
  final Map<String, GlobalKey> _playerKeys = <String, GlobalKey>{};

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
    if (widget.own) {
      people.insert(0, StoryViewerScreen.ownKey);
    } else if (!people.contains(widget.username)) {
      people
        ..clear()
        ..add(widget.username);
    }
    final card = StoryCard.of(context);
    // On a card window the pages lie in a strip twice the window's width,
    // so the people past either edge are drawn when the row moves.
    final fraction = card == null
        ? 1.0
        : card.pitch / (StoryCard.stripWidthFactor * card.window.width);
    final target = widget.own ? 0 : people.indexOf(widget.username);
    // The tray can arrive after the first frame: until the viewer moves,
    // the opened person stays the current page as the people fill in.
    final regrown = !_moved && people.length != _count;
    if (_pages == null ||
        regrown ||
        (_pages!.viewportFraction - fraction).abs() > 1e-6) {
      final initial = _pages == null || !_moved ? target : _page;
      _pages?.dispose();
      _pages = PageController(
        initialPage: initial < 0 ? 0 : initial,
        viewportFraction: fraction,
      );
      _page = initial < 0 ? 0 : initial;
    }
    _count = people.length;
    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: AppFixedColors.mediaBlack,
      body: StoryGround(
        child: _strip(
          card,
          people.length,
          PageView.builder(
            controller: _pages,
            itemCount: people.length,
            onPageChanged: (i) => setState(() {
              _page = i;
              _moved = true;
            }),
            itemBuilder: (context, i) {
              final person = _Person(
                playerKey: _playerKeys.putIfAbsent(
                  people[i],
                  () => GlobalKey(debugLabel: 'story player ${people[i]}'),
                ),
                username: people[i],
                active: i == _page,
                onClose: _close,
                onNext: () => _go(i + 1, people.length),
                onPrevious: () => _go(i - 1, people.length),
              );
              if (card == null) return person;
              return _CardPage(
                card: card,
                controller: _pages!,
                index: i,
                username: people[i],
                onOpen: () => _go(i, people.length),
                child: person,
              );
            },
          ),
        ),
      ),
    );
  }

  /// On a medium or expanded window the row of cards stops at the window's
  /// margins at the first and the last person, so the people beside the
  /// current card fill the width instead of the dark ground.
  Widget _strip(StoryCard? card, int count, Widget pages) {
    if (card == null) return pages;
    final strip = StoryCard.stripWidthFactor * card.window.width;
    return ClipRect(
      child: AnimatedBuilder(
        animation: _pages!,
        builder: (context, child) {
          final page = _pages!.hasClients && _pages!.position.haveDimensions
              ? (_pages!.page ?? _page.toDouble())
              : _pages!.initialPage.toDouble();
          return Transform.translate(
            offset: Offset(StoryCard.stripShift(card, page, count), 0),
            child: child,
          );
        },
        child: OverflowBox(minWidth: strip, maxWidth: strip, child: pages),
      ),
    );
  }
}

/// One person's page on a medium or expanded window: the playing card
/// centred when it is the current page, and a smaller dimmed card (the first
/// picture) for the people beside it.
class _CardPage extends ConsumerWidget {
  const _CardPage({
    required this.card,
    required this.controller,
    required this.index,
    required this.username,
    required this.onOpen,
    required this.child,
  });

  final StoryCard card;
  final PageController controller;
  final int index;
  final String username;
  final VoidCallback onOpen;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = controller.hasClients
        ? (controller.page ?? controller.initialPage.toDouble())
        : controller.initialPage.toDouble();
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final page = controller.hasClients
            ? (controller.page ?? current)
            : current;
        final away = (page - index).abs().clamp(0.0, 1.0);
        final scale = 1 - (1 - StoryCard.neighbourScale) * away;
        final top = card.blockTop;
        return Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            Positioned(
              left: 0,
              right: 0,
              top: top,
              height: card.blockHeight,
              // A page is narrower than the card in landscape (the gap
              // and the peeks share the window), so the card keeps its own
              // width and is centred in the page.
              child: OverflowBox(
                minWidth: card.width,
                maxWidth: card.width,
                child: Transform.scale(
                  scale: scale,
                  alignment: Alignment(0, -1 + card.height / card.blockHeight),
                  child: away < 0.5
                      ? child
                      : _Neighbour(
                          card: card,
                          username: username,
                          onOpen: onOpen,
                        ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _Neighbour extends ConsumerWidget {
  const _Neighbour({
    required this.card,
    required this.username,
    required this.onOpen,
  });

  final StoryCard card;
  final String username;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // An ad has no story group: its own picture is the peek.
    final isAd = username.startsWith('ad:');
    final adUrl = isAd
        ? (ref.watch(homeStoryTrayProvider).value ?? const [])
              .where((e) => e.username == username)
              .firstOrNull
              ?.ad
              ?.mediaUrl
        : null;
    final group = isAd
        ? null
        : (username == StoryViewerScreen.ownKey
                  ? ref.watch(ownStoryGroupProvider)
                  : ref.watch(storyGroupProvider(username)))
              .value;
    final first = group != null && group.items.isNotEmpty
        ? group.items.first
        : null;
    final peek = first?.mediaAsset ?? adUrl;
    return Align(
      alignment: Alignment.topCenter,
      child: GestureDetector(
        onTap: onOpen,
        child: SizedBox(
          width: card.width,
          height: card.height,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(StoryCard.radius),
            child: Stack(
              fit: StackFit.expand,
              children: <Widget>[
                ColoredBox(color: context.appColors.bgSurface),
                if (peek != null)
                  Image(
                    image: seedMediaImage(peek, width: ImageWidth.screen),
                    fit: BoxFit.cover,
                    excludeFromSemantics: true,
                  ),
                const MediaOverlay(kind: MediaOverlayKind.dim),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Person extends ConsumerWidget {
  const _Person({
    required this.playerKey,
    required this.username,
    required this.active,
    required this.onClose,
    required this.onNext,
    required this.onPrevious,
  });

  final GlobalKey playerKey;
  final String username;
  final bool active;
  final VoidCallback onClose;
  final VoidCallback onNext;
  final VoidCallback onPrevious;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    if (username.startsWith('ad:')) {
      final ad = (ref.watch(homeStoryTrayProvider).value ?? const [])
          .where((e) => e.username == username)
          .firstOrNull
          ?.ad;
      final card = StoryCard.of(context);
      final view = ad == null
          ? const StoryLoadingView()
          : StoryAdPage(
              key: playerKey,
              ad: ad,
              active: active,
              onClose: onClose,
              onNext: onNext,
            );
      return card == null ? view : _framed(card, view);
    }
    final mine = username == StoryViewerScreen.ownKey;
    final group = mine
        ? ref.watch(ownStoryGroupProvider)
        : ref.watch(storyGroupProvider(username));
    final card = StoryCard.of(context);
    if (mine) {
      final view = switch (group) {
        AsyncValue(:final value?) when value.items.isNotEmpty => StoryPlayer(
          key: ownStoryPlayerKey,
          group: value,
          own: true,
          active: active,
          onClose: onClose,
          onNextPerson: onNext,
          onPreviousPerson: onPrevious,
        ),
        AsyncError() => StoryProblemView(
          title: l10n.storyOwnLoadErrorTitle,
          body: l10n.storyLoadErrorBody,
          actionLabel: l10n.homeTryAgain,
          onAction: () => retryOwnStories(ref.invalidate),
          onClose: onClose,
        ),
        _ => const StoryLoadingView(),
      };
      return card == null ? view : _framed(card, view);
    }
    final view = switch (group) {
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
    return card == null ? view : _framed(card, view);
  }

  Widget _framed(StoryCard card, Widget view) => Align(
    alignment: Alignment.topCenter,
    child: StoryCardFrame(card: card, child: view),
  );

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
