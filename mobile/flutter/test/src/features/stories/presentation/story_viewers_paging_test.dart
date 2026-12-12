import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/stories/data/story_repository_fake.dart';
import 'package:apparule/src/features/stories/domain/story.dart';
import 'package:apparule/src/features/stories/presentation/story_viewers_sheet.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/paged_list_checks.dart';
import '../../../../helpers/pump_app.dart';

/// 45 viewers in pages of 20, every page read recorded.
class _Stories extends StoryRepositoryFake {
  _Stories(this.probe);

  final PageProbe probe;

  @override
  Future<PagedPage<StoryViewer>> viewersPage(
    String itemId, {
    String? cursor,
  }) async {
    probe.read(cursor);
    return pageOfList(<StoryViewer>[
      for (var i = 0; i < 45; i++)
        StoryViewer(
          username: 'viewer$i',
          displayName: 'Viewer $i',
          avatarAsset: '',
          seenAt: DateTime(2026, 12, 11),
        ),
    ], cursor);
  }
}

void main() {
  pagedListTests(
    'Story viewers',
    pullToRefresh: false,
    open: (tester) async {
      final probe = PageProbe();
      tester.view
        ..physicalSize = const Size(393, 700)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpApp(
        StoryViewersSheet(
          item: StoryItem(
            id: 's1',
            author: 'maisonadaora',
            displayName: 'Maison Adaora',
            avatarAsset: '',
            mediaAsset: '',
            createdAt: DateTime(2026, 12, 11),
            expiresAt: DateTime(2026, 12, 12),
            isOwn: true,
          ),
        ),
        storyRepository: _Stories(probe),
        reducedMotion: true,
      );
      await tester.pumpAndSettle();
      return probe;
    },
    row: (i) => 'Viewer $i',
  );
}
