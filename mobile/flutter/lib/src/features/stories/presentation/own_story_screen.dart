import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/features/stories/presentation/story_player.dart';
import 'package:apparule/src/features/stories/presentation/story_providers.dart';
import 'package:apparule/src/features/stories/presentation/story_states.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Story Viewer · Own` frames: your own story with the Seen by
/// strip where the reply bar would be; a tap on the strip, a swipe up or the
/// menu opens the viewers sheet. With no story it opens the creator.
class OwnStoryScreen extends ConsumerWidget {
  const OwnStoryScreen({super.key});

  void _close(BuildContext context) {
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    } else {
      const HomeRoute().go(context);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final group = ref.watch(ownStoryGroupProvider);
    if (group.value case final g? when g.items.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) const StoryCreatorRoute().pushReplacement(context);
      });
    }
    final card = StoryCard.of(context);
    final view = switch (group) {
      AsyncValue(:final value?) when value.items.isNotEmpty => StoryPlayer(
        group: value,
        own: true,
        onClose: () => _close(context),
        onNextPerson: () => _close(context),
        onPreviousPerson: () {},
      ),
      AsyncError() => StoryProblemView(
        title: l10n.storyOwnLoadErrorTitle,
        body: l10n.storyLoadErrorBody,
        actionLabel: l10n.homeTryAgain,
        onAction: () => ref.invalidate(ownStoryGroupProvider),
        onClose: () => _close(context),
      ),
      _ => const StoryLoadingView(),
    };
    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: Colors.black,
      body: StoryGround(
        child: card == null
            ? view
            : Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: EdgeInsets.only(top: card.blockTop),
                  child: StoryCardFrame(card: card, child: view),
                ),
              ),
      ),
    );
  }
}
