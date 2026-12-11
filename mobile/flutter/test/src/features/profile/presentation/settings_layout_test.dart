import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/presentation/settings_screen.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/pump_variant.dart';

/// Settings positions against the Figma frames (562:21420 iOS, 567:46235
/// Android): the content starts under the status bar and the 44 px (iOS) or
/// 52 px (Android) header, section heads are 48 px, rows 56 px, the icon
/// sits 16 px in, the text 54 px in and the chevron ends 16 px from the
/// right edge.
void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);

  const frames = <(String, TargetPlatform, Size, double, double)>[
    ('iOS', TargetPlatform.iOS, Size(393, 852), 54, 44),
    ('Android', TargetPlatform.android, Size(412, 915), 24, 52),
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
      final offsets = <double>[
        for (final w in <Widget>[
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
        ])
          tester.getTopLeft(find.byWidget(w)).dy - contentTop,
      ];
      // Rows are at least the old 56 and all one height; heads stay 48.
      final rowHeight = tester.getSize(find.byWidget(rows[0])).height;
      expect(rowHeight, greaterThanOrEqualTo(56));
      // The first head sits a little under the header (the page's top room).
      final base = offsets.first;
      expect(base, inInclusiveRange(0, 16));
      expect(
        <double>[for (final o in offsets) o - base],
        <double>[
          0,
          48,
          48 + rowHeight,
          48 + 2 * rowHeight,
          48 + 3 * rowHeight,
          96 + 3 * rowHeight,
          96 + 4 * rowHeight,
          96 + 5 * rowHeight,
          96 + 6 * rowHeight,
          96 + 7 * rowHeight,
          144 + 7 * rowHeight,
          144 + 8 * rowHeight,
          144 + 9 * rowHeight,
        ],
      );

      for (final w in <Widget>[heads[0], heads[1], heads[2]]) {
        expect(tester.getSize(find.byWidget(w)), Size(size.width, 48));
      }
      for (final w in rows) {
        expect(
          tester.getSize(find.byWidget(w)),
          Size(size.width, rowHeight),
        );
      }

      // Edit Profile: the 24 px icon 16 px in, the text 54 px in and the
      // 20 px chevron ending 16 px from the edge, all centred in the row.
      final row = find.widgetWithText(AppFlatRow, 'Edit Profile');
      final rowRect = tester.getRect(row);
      final icon = tester.getRect(
        find.descendant(of: row, matching: find.byType(Icon)).first,
      );
      final chevron = tester.getRect(
        find.descendant(of: row, matching: find.byType(Icon)).last,
      );
      expect(icon.left, 16);
      expect(icon.size, const Size(24, 24));
      expect(icon.center.dy, rowRect.center.dy);
      expect(chevron.right, size.width - 16);
      expect(chevron.size, const Size(20, 20));
      final title = tester.getRect(
        find.descendant(of: row, matching: find.text('Edit Profile')),
      );
      final detail = tester.getRect(
        find.descendant(of: row, matching: find.text('Name, bio and photo')),
      );
      expect(title.left, 54);
      expect(detail.left, 54);
      expect(title.top - rowRect.top, closeTo(8.5, 0.6));
      expect(detail.top - rowRect.top, closeTo(30, 0.6));

      // Appearance: the value ends 14 px before the chevron.
      final appearance = find.widgetWithText(AppFlatRow, 'Appearance');
      final value = tester.getRect(
        find.descendant(of: appearance, matching: find.text('System')),
      );
      final appearanceChevron = tester.getRect(
        find.descendant(of: appearance, matching: find.byType(Icon)).last,
      );
      expect(appearanceChevron.right, size.width - 16);
      expect(value.right, closeTo(appearanceChevron.left - 14, 0.6));

      // The bar title is centred on the screen.
      expect(
        tester.getCenter(find.text('Settings')).dx,
        closeTo(size.width / 2, 0.6),
      );
    });
  }
}
