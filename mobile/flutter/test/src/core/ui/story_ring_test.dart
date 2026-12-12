import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../helpers/pump_app.dart';

void main() {
  testWidgets('a person with no story shows the bare, undimmed photo', (
    tester,
  ) async {
    await tester.pumpApp(
      const Center(
        child: StoryRing(
          name: 'Apparule',
          image: null,
          kind: StoryRingKind.none,
          size: StoryRingSize.xl,
        ),
      ),
    );
    final photo = tester.getRect(find.byType(Avatar).first);
    expect(photo.size, const Size.square(56));
    final box = tester.getRect(find.byType(StoryRing));
    expect(box.size, const Size.square(86));
    final dimmed = find.descendant(
      of: find.byType(StoryRing),
      matching: find.byWidgetPredicate(
        (w) => w is Opacity || w is AnimatedOpacity,
      ),
    );
    expect(dimmed, findsNothing);
  });

  testWidgets('the photo fills its circle with the border drawn over it', (
    tester,
  ) async {
    await tester.pumpApp(
      const Center(
        child: StoryRing(
          name: 'Apparule',
          image: AssetImage('assets/seed/dev/missing.jpg'),
          kind: StoryRingKind.seen,
          size: StoryRingSize.post,
        ),
      ),
    );
    final clip =
        find
                .descendant(
                  of: find.byType(StoryRing),
                  matching: find.byWidgetPredicate(
                    (w) =>
                        w is Container &&
                        w.clipBehavior == Clip.antiAlias &&
                        w.foregroundDecoration != null,
                  ),
                )
                .evaluate()
                .single
                .widget
            as Container;
    expect((clip.decoration! as BoxDecoration).border, isNull);
  });
}
