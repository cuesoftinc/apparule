import 'package:apparule/src/core/ui/action_rail.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_component.dart';

AppActionRail _rail({
  bool liked = false,
  bool saved = false,
  VoidCallback? onLike,
  VoidCallback? onComment,
  VoidCallback? onSave,
  VoidCallback? onShare,
}) => AppActionRail(
  likes: '12.4k',
  comments: '348',
  saves: '2.1k',
  shares: '96',
  likeLabel: 'Like',
  commentLabel: 'Comment',
  saveLabel: 'Save',
  shareLabel: 'Share',
  liked: liked,
  saved: saved,
  onLike: onLike,
  onComment: onComment,
  onSave: onSave,
  onShare: onShare,
);

void main() {
  group('AppActionRail', () {
    testWidgets('shows the four glyphs and the counts as given', (
      tester,
    ) async {
      await pumpComponent(tester, _rail());
      for (final icon in <IconData>[
        AppIcons.heart,
        AppIcons.comment,
        AppIcons.bookmark,
        AppIcons.share,
      ]) {
        expect(find.byIcon(icon), findsOneWidget);
      }
      for (final count in <String>['12.4k', '348', '2.1k', '96']) {
        expect(find.text(count), findsOneWidget);
      }
    });

    testWidgets('each button reports its own tap', (tester) async {
      final taps = <String>[];
      await pumpComponent(
        tester,
        _rail(
          onLike: () => taps.add('like'),
          onComment: () => taps.add('comment'),
          onSave: () => taps.add('save'),
          onShare: () => taps.add('share'),
        ),
      );
      for (final icon in <IconData>[
        AppIcons.heart,
        AppIcons.comment,
        AppIcons.bookmark,
        AppIcons.share,
      ]) {
        await tester.tap(find.byIcon(icon));
        await tester.pump();
      }
      expect(taps, <String>['like', 'comment', 'save', 'share']);
    });

    for (final brightness in Brightness.values) {
      testWidgets('Liked and Saved draw the accent tint (${brightness.name})', (
        tester,
      ) async {
        final colors = colorsOf(brightness);
        await pumpComponent(tester, _rail(), brightness: brightness);
        expect(fillOf(colors.accentTint), findsNothing);
        await pumpComponent(tester, _rail(liked: true), brightness: brightness);
        expect(fillOf(colors.accentTint), findsOneWidget);
        await pumpComponent(
          tester,
          _rail(liked: true, saved: true),
          brightness: brightness,
        );
        expect(fillOf(colors.accentTint), findsNWidgets(2));
      });
    }

    testWidgets('counts are on-media text in both themes', (tester) async {
      for (final brightness in Brightness.values) {
        await pumpComponent(tester, _rail(), brightness: brightness);
        expect(
          tester.widget<Text>(find.text('348')).style!.color,
          colorsOf(brightness).textOnMedia,
        );
      }
    });
  });
}
