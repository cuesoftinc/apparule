import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/presentation/settings_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/pump_variant.dart';

/// Settings positions against the Figma frames (562:21420 iOS, 567:46235
/// Android): the content starts under the status bar and the 56 px (iOS) or
/// 60 px (Android) header, the first section head is 48 px, later heads have
/// the 32 section gap above, rows are 60 px, the icon sits 20 px in, the
/// text 60 px in and the chevron ends 20 px from the right edge.
void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);

  const frames = <(String, TargetPlatform, Size, double, double)>[
    ('iOS', TargetPlatform.iOS, Size(393, 852), 54, 56),
    ('Android', TargetPlatform.android, Size(412, 915), 24, 60),
  ];

  // The bundled faces, so layout is measured with the real glyph widths and
  // not the test font's square em.
  setUpAll(() async {
    const faces = <String, List<String>>{
      'Space Grotesk': <String>[
        'assets/fonts/SpaceGrotesk-Medium.ttf',
        'assets/fonts/SpaceGrotesk-Bold.ttf',
      ],
      'Plus Jakarta Sans': <String>[
        'assets/fonts/PlusJakartaSans-Regular.ttf',
        'assets/fonts/PlusJakartaSans-SemiBold.ttf',
        'assets/fonts/PlusJakartaSans-Bold.ttf',
      ],
    };
    for (final MapEntry(:key, :value) in faces.entries) {
      final loader = FontLoader(key);
      for (final asset in value) {
        loader.addFont(rootBundle.load(asset));
      }
      await loader.load();
    }
  });

  for (final (name, platform, size, status, header) in frames) {
    testWidgets('Settings $name rows sit where the frame puts them', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      await tester.pumpVariant(
        const SettingsScreen(),
        (name: name, platform: platform, mode: ThemeMode.light),
        profileRepository: ProfileRepositoryFake(now: () => pinned),
        size: size,
      );
      tester.view
        ..padding = FakeViewPadding(top: status)
        ..viewPadding = FakeViewPadding(top: status);
      await tester.pumpAndSettle();

      final contentTop = status + header;
      final heads = tester.widgetList(find.byType(AppSectionHead)).toList();
      final rows = tester.widgetList(find.byType(AppFlatRow)).toList();
      expect(heads, hasLength(3));
      expect(rows, hasLength(10));

      // Section heads and rows in screen order, as offsets from the content.
      final ordered = <Widget>[
        heads[0],
        rows[0],
        rows[1],
        rows[2],
        heads[1],
        rows[3],
        rows[4],
        rows[5],
        rows[6],
        heads[2],
        rows[7],
        rows[8],
        rows[9],
      ];
      final tops = <double>[
        for (final w in ordered)
          tester.getTopLeft(find.byWidget(w)).dy - contentTop,
      ];
      final heights = <double>[
        for (final w in ordered) tester.getSize(find.byWidget(w)).height,
      ];
      expect(tops.first, 0);
      // Every part starts where the one above ends.
      for (var i = 1; i < ordered.length; i++) {
        expect(tops[i], tops[i - 1] + heights[i - 1], reason: 'part $i');
      }

      // The first head is a 48 row; a later head has the 32 section gap above
      // its label and 8 below; every row is the 60 row.
      expect(heights.first, 48);
      for (final w in <Widget>[heads[1], heads[2]]) {
        final head = tester.getRect(find.byWidget(w));
        final label = tester.getRect(
          find.descendant(of: find.byWidget(w), matching: find.byType(Text)),
        );
        expect(label.top - head.top, 32);
        expect(head.bottom - label.bottom, 8);
      }
      // A row whose detail wraps (Body) grows with its text; every other
      // row is exactly 60.
      final body = tester.getSize(find.widgetWithText(AppFlatRow, 'Body'));
      expect(body.height, greaterThanOrEqualTo(60));
      for (final w in rows) {
        final rowSize = tester.getSize(find.byWidget(w));
        expect(rowSize.width, size.width);
        if (find
            .descendant(of: find.byWidget(w), matching: find.text('Body'))
            .evaluate()
            .isEmpty) {
          expect(rowSize.height, 60);
        }
      }

      // Edit Profile: the 24 px icon 20 px in, the text 60 px in and the
      // 20 px chevron ending 20 px from the edge, all centred in the row.
      final row = find.widgetWithText(AppFlatRow, 'Edit Profile');
      final rowRect = tester.getRect(row);
      final icon = tester.getRect(
        find.descendant(of: row, matching: find.byType(Icon)).first,
      );
      final chevron = tester.getRect(
        find.descendant(of: row, matching: find.byType(Icon)).last,
      );
      expect(icon.left, 20);
      expect(icon.size, const Size(24, 24));
      expect(icon.center.dy, rowRect.center.dy);
      expect(chevron.right, size.width - 20);
      expect(chevron.size, const Size(20, 20));
      final title = tester.getRect(
        find.descendant(of: row, matching: find.text('Edit Profile')),
      );
      final detail = tester.getRect(
        find.descendant(of: row, matching: find.text('Name, bio and photo')),
      );
      expect(title.left, 60);
      expect(detail.left, 60);
      expect(
        (title.top + detail.bottom) / 2,
        closeTo(rowRect.center.dy, 1),
      );

      // Appearance: the value ends 16 px before the chevron.
      final appearance = find.widgetWithText(AppFlatRow, 'Appearance');
      final value = tester.getRect(
        find.descendant(of: appearance, matching: find.text('System')),
      );
      final appearanceChevron = tester.getRect(
        find.descendant(of: appearance, matching: find.byType(Icon)).last,
      );
      expect(appearanceChevron.right, size.width - 20);
      expect(value.right, closeTo(appearanceChevron.left - 16, 0.6));

      // The bar title is centred on the screen.
      expect(
        tester.getCenter(find.text('Settings')).dx,
        closeTo(size.width / 2, 0.6),
      );
    });
  }
}
