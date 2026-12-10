import 'package:apparule/src/core/theme/tokens/fixed_colors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/stories/presentation/story_player.dart';
import 'package:apparule/src/features/stories/presentation/story_providers.dart';
import 'package:apparule/src/features/stories/presentation/story_states.dart';
import 'package:apparule/src/features/stories/presentation/story_viewer_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

/// The Figma `Story Viewer · Own` frames: your own story with the Seen by
/// strip where the reply bar would be; a tap on the strip, a swipe up or the
/// menu opens the viewers sheet. With no story it opens the creator, or
/// closes where the server said no story can be made.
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
      // Where the server said no story can be made there is nothing to
      // open: back out rather than land on a creator that says so.
      final off =
          ref.read(capabilitiesProvider).answer(Capability.uploadsImages) ==
          CapabilityAnswer.off;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        if (off) {
          _close(context);
        } else {
          const StoryCreatorRoute().pushReplacement(context);
        }
      });
    }
    final card = StoryCard.of(context);
    if (card != null) return const StoryViewerScreen(username: '', own: true);
    final view = switch (group) {
      AsyncValue(:final value?) when value.items.isNotEmpty => StoryPlayer(
        key: ownStoryPlayerKey,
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
        onAction: () => retryOwnStories(ref.invalidate),
        onClose: () => _close(context),
      ),
      _ => const StoryLoadingView(),
    };
    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: AppFixedColors.mediaBlack,
      body: StoryGround(child: view),
    );
  }
}
