import 'package:apparule/src/core/ui/button.dart';
import 'package:apparule/src/core/ui/profile_header.dart';
import 'package:apparule/src/core/ui/story_ring.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';

/// The profile header on the 20 page margin: the 86 px avatar, stats that
/// are 44 px targets, the two buttons one row apart by the 12 item gap.
void main() {
  Future<void> pumpHeader(WidgetTester tester) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      ProfileHeader(
        kind: ProfileHeaderKind.own,
        name: 'Temitope Adeyemi',
        image: null,
        bio: 'Lagos',
        stats: <ProfileStat>[
          ProfileStat(figure: '2', label: 'Looks', onPressed: () {}),
          ProfileStat(figure: '0', label: 'Followers', onPressed: () {}),
          ProfileStat(figure: '2', label: 'Following', onPressed: () {}),
        ],
        primaryLabel: 'Edit Profile',
        onPrimary: () {},
        secondaryLabel: 'Share Profile',
        onSecondary: () {},
      ),
    );
  }

  testWidgets('the avatar, name and buttons start on the 20 margin', (
    tester,
  ) async {
    await pumpHeader(tester);

    final ring = tester.getRect(find.byType(StoryRing));
    expect(ring.left, 20);
    expect(ring.size, const Size(86, 86));
    expect(tester.getRect(find.text('Temitope Adeyemi')).left, 20);
    final edit = tester.getRect(find.widgetWithText(Button, 'Edit Profile'));
    final share = tester.getRect(find.widgetWithText(Button, 'Share Profile'));
    expect(edit.left, 20);
    expect(share.right, 390 - 20);
    expect(share.left - edit.right, 12);
    expect(edit.height, share.height);
  });

  testWidgets('the buttons are equal grey 40 buttons, the bio runs to 3', (
    tester,
  ) async {
    await pumpHeader(tester);

    for (final label in <String>['Edit Profile', 'Share Profile']) {
      final button = tester.widget<Button>(find.widgetWithText(Button, label));
      expect(button.kind, ButtonKind.tonal, reason: label);
      expect(button.size, ButtonSize.sm, reason: label);
      expect(tester.getSize(find.widgetWithText(Button, label)).height, 40);
    }
    final bio = tester.widget<Text>(find.text('Lagos'));
    expect(bio.maxLines, 3);
  });

  testWidgets('every stat is a 44 target', (tester) async {
    await pumpHeader(tester);

    for (final label in <String>['Looks', 'Followers', 'Following']) {
      final tap = find.ancestor(
        of: find.text(label),
        matching: find.byType(AppTapArea),
      );
      expect(
        tester.getSize(tap.first).height,
        greaterThanOrEqualTo(44),
        reason: label,
      );
    }
  });
}
