import 'dart:io';

import 'package:apparule/src/core/ui/adaptive/adaptive_frame.dart';
import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/app_platform.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/ui_kit.dart' show AppPhoto;
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/profile/presentation/profile_tiles.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../helpers/boot_app.dart';
import '../../helpers/pump_app.dart';
import 'adaptive_helpers.dart';

/// Every photo grid keeps one gap on both axes. The measures read the drawn
/// picture of each tile, never its cell, so a picture drawn smaller than its
/// cell (the phone's extra gap under each row) fails here.
const List<Size> _windows = <Size>[
  Size(393, 852),
  Size(744, 1133),
  Size(834, 1194),
  Size(1133, 744),
];

const double _tolerance = 0.5;

String _name(Size size) => '${size.width.toInt()}x${size.height.toInt()}';

List<Post> _posts() => <Post>[
  for (var i = 0; i < 60; i++)
    Post(
      id: 'p$i',
      designer: const PostDesigner(
        id: 'd',
        username: 'iyabo.asooke',
        displayName: 'Iyabo',
      ),
      caption: 'Look $i',
      styleTags: const <String>[],
      media: <PostMedia>[PostMedia(url: '/none/$i.jpg', altText: 'Look $i')],
      likeCount: 0,
      commentCount: 0,
      createdAt: DateTime.utc(2026, 7, 22),
    ),
];

/// The drawn picture rect of every built [ReelGridTile], with its cell.
List<({Rect cell, Rect picture})> _tiles(WidgetTester tester) {
  final tiles = find.byType(ReelGridTile);
  return <({Rect cell, Rect picture})>[
    for (var i = 0; i < tiles.evaluate().length; i++)
      (
        cell: tester.getRect(tiles.at(i)),
        picture: tester.getRect(
          find
              .descendant(of: tiles.at(i), matching: find.byType(AppPhoto))
              .first,
        ),
      ),
  ];
}

/// Asserts the picture rects form a perfect grid: each fills its cell, the
/// horizontal gaps and the vertical gaps are all [photoGridGap].
void _expectPerfectGrid(
  List<({Rect cell, Rect picture})> tiles, {
  required String where,
}) {
  expect(tiles.length, greaterThan(3), reason: '$where: tiles built');
  for (final (i, t) in tiles.indexed) {
    expect(
      t.picture.left,
      closeTo(t.cell.left, _tolerance),
      reason: '$where tile $i left',
    );
    expect(
      t.picture.top,
      closeTo(t.cell.top, _tolerance),
      reason: '$where tile $i top',
    );
    expect(
      t.picture.width,
      closeTo(t.cell.width, _tolerance),
      reason: '$where tile $i picture width fills the cell',
    );
    expect(
      t.picture.height,
      closeTo(t.cell.height, _tolerance),
      reason: '$where tile $i picture height fills the cell',
    );
  }
  final firstTop = tiles.first.picture.top;
  final firstRow = tiles
      .where((t) => (t.picture.top - firstTop).abs() < _tolerance)
      .toList();
  final columns = firstRow.length;
  expect(columns, greaterThan(1), reason: '$where: columns');
  final horizontal = <double>[
    for (var i = 1; i < columns; i++)
      firstRow[i].picture.left - firstRow[i - 1].picture.right,
  ];
  final rows = <Rect>[
    for (var i = 0; i + columns <= tiles.length; i += columns) tiles[i].picture,
  ];
  expect(rows.length, greaterThan(1), reason: '$where: at least two rows');
  final vertical = <double>[
    for (var i = 1; i < rows.length; i++) rows[i].top - rows[i - 1].bottom,
  ];
  for (final gap in horizontal) {
    expect(gap, closeTo(photoGridGap, _tolerance), reason: '$where across');
  }
  for (final gap in vertical) {
    expect(gap, closeTo(photoGridGap, _tolerance), reason: '$where down');
  }
  expect(
    horizontal.first,
    closeTo(vertical.first, _tolerance),
    reason: '$where: across equals down',
  );
  for (var i = 0; i + columns < tiles.length; i++) {
    expect(
      tiles[i + columns].picture.left,
      closeTo(tiles[i].picture.left, _tolerance),
      reason: '$where: columns align',
    );
  }
}

Future<void> _openDiscover(WidgetTester tester, Size size) async {
  useWindow(tester, size);
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
  );
  routerOf(tester).go('/discover');
  await tester.pumpAndSettle();
  await tester.drag(find.byType(ReelGridTile).first, const Offset(0, -250));
  await tester.pumpAndSettle();
}

Future<void> _pumpProfileGrid(
  WidgetTester tester,
  Size size, {
  required bool loading,
}) async {
  useWindow(tester, size);
  final windowClass = WindowClass.of(size);
  await tester.pumpApp(
    reducedMotion: true,
    AdaptiveFrame(
      spec: adaptiveSpecFor('/profile', windowClass),
      platform: AppPlatform.ios,
      rail: const SizedBox.shrink(),
      child: CustomScrollView(
        slivers: <Widget>[
          if (loading)
            ProfileTilesSkeleton(pane: size.width >= WindowClass.expandedMin)
          else
            ProfileTabSliver(
              username: 'iyabo.asooke',
              tab: ProfileTab.looks,
              looks: _posts(),
              own: false,
              shopperLooksAreSaved: false,
              pane: size.width >= WindowClass.expandedMin,
            ),
        ],
      ),
    ),
  );
  await tester.pump();
}

/// Index of the matching close bracket for the opener at [open].
int _close(String text, int open) {
  var depth = 0;
  for (var i = open; i < text.length; i++) {
    final c = text[i];
    if (c == '(' || c == '[' || c == '{') depth++;
    if (c == ')' || c == ']' || c == '}') {
      depth--;
      if (depth == 0) return i;
    }
  }
  return text.length - 1;
}

/// The top-level `name: value` arguments of the call opening at [open].
Map<String, String> _args(String text, int open) {
  final end = _close(text, open);
  final args = <String, String>{};
  var depth = 0;
  var start = open + 1;
  for (var i = open + 1; i <= end; i++) {
    final c = text[i];
    if (c == '(' || c == '[' || c == '{') depth++;
    if (c == ')' || c == ']' || c == '}') depth--;
    if ((c == ',' && depth == 0) || i == end) {
      final arg = text.substring(start, i).trim();
      final colon = arg.indexOf(':');
      if (colon > 0 && RegExp(r'^\w+$').hasMatch(arg.substring(0, colon))) {
        args[arg.substring(0, colon)] = arg.substring(colon + 1).trim();
      }
      start = i + 1;
    }
  }
  return args;
}

/// Wraps whose across and down gaps differ on purpose: text, chip and swatch
/// rows, and the live-summary stat blocks. A tile grid never belongs here.
const Map<String, String> _unequalWraps = <String, String>{
  'lib/src/core/ui/feed_post.dart': 'price line: figures beside a caption',
  'lib/src/features/feed/presentation/look_sheet.dart':
      'price line: figures beside a caption',
  'lib/src/features/tryon/presentation/try_on_screen.dart':
      'fabric and colour swatch rows under a label',
  'lib/src/features/live_events/presentation/go_live_summary_screen.dart':
      'stat blocks: a number over a caption',
  'lib/src/features/orders/presentation/pad/orders_pad.dart':
      'price line: the price beside its status badge',
};

void main() {
  group('photoGridDelegate', () {
    test('one gap on both axes', () {
      final byHeight = photoGridDelegate(columns: 3, tileHeight: 172);
      expect(byHeight.mainAxisSpacing, photoGridGap);
      expect(byHeight.crossAxisSpacing, photoGridGap);
      final byAspect = photoGridDelegate(columns: 3, aspectRatio: 0.75);
      expect(byAspect.mainAxisSpacing, byAspect.crossAxisSpacing);
      expect(byAspect.mainAxisSpacing, photoGridGap);
      expect(photoGridCellWidth(393, 3), closeTo(129.667, 0.001));
    });
  });

  for (final size in _windows) {
    group('perfect grids at ${_name(size)}', () {
      testWidgets('Discover pictures sit on equal gaps', (tester) async {
        await _openDiscover(tester, size);
        _expectPerfectGrid(_tiles(tester), where: 'Discover ${_name(size)}');
        expect(tester.takeException(), isNull);
      });

      testWidgets('profile pictures sit on equal gaps', (tester) async {
        await _pumpProfileGrid(tester, size, loading: false);
        _expectPerfectGrid(_tiles(tester), where: 'Profile ${_name(size)}');
        expect(tester.takeException(), isNull);
      });

      testWidgets('profile skeleton shares the loaded geometry', (
        tester,
      ) async {
        await _pumpProfileGrid(tester, size, loading: true);
        final skeletons = find.byType(Skeleton);
        final rects = <Rect>[
          for (var i = 0; i < skeletons.evaluate().length; i++)
            tester.getRect(skeletons.at(i)),
        ];
        expect(rects.length, 6, reason: 'six skeleton tiles');
        final across = rects[1].left - rects[0].right;
        final down = rects[3].top - rects[0].bottom;
        expect(across, closeTo(photoGridGap, _tolerance));
        expect(down, closeTo(photoGridGap, _tolerance));
        expect(across, closeTo(down, _tolerance));

        await _pumpProfileGrid(tester, size, loading: false);
        final loaded = _tiles(tester);
        expect(rects[0].width, closeTo(loaded[0].picture.width, _tolerance));
        expect(rects[0].height, closeTo(loaded[0].picture.height, _tolerance));
        expect(rects[0].left, closeTo(loaded[0].picture.left, _tolerance));
      });
    });
  }

  group('grid gap lock', () {
    final dartFiles = <File>[
      for (final entity in Directory('lib').listSync(recursive: true))
        if (entity is File && entity.path.endsWith('.dart')) entity,
    ];

    test('every grid delegate and GridView has one gap on both axes', () {
      var grids = 0;
      final offenders = <String>[];
      final opener = RegExp(
        r'(SliverGridDelegateWith\w+|GridView(?:\.\w+)?)\(',
      );
      for (final file in dartFiles) {
        final text = file.readAsStringSync();
        for (final m in opener.allMatches(text)) {
          final args = _args(text, m.end - 1);
          grids++;
          final main = args['mainAxisSpacing'] ?? '0';
          final cross = args['crossAxisSpacing'] ?? '0';
          if (main != cross) offenders.add('${file.path}: $main vs $cross');
        }
      }
      expect(grids, greaterThan(2), reason: 'the scan read the grids');
      expect(offenders, isEmpty);
    });

    test(
      'a Wrap with both gaps is a grid unless it is listed with a reason',
      () {
        var wraps = 0;
        final offenders = <String>[];
        for (final file in dartFiles) {
          final text = file.readAsStringSync();
          for (final m in RegExp(r'\bWrap\(').allMatches(text)) {
            final args = _args(text, m.end - 1);
            final across = args['spacing'];
            final down = args['runSpacing'];
            if (across == null || down == null) continue;
            wraps++;
            if (across != down && !_unequalWraps.containsKey(file.path)) {
              offenders.add('${file.path}: $across vs $down');
            }
          }
        }
        expect(wraps, greaterThan(2), reason: 'the scan read the wraps');
        expect(offenders, isEmpty);
      },
    );

    test('a photo grid is built with photoGridDelegate', () {
      final offenders = <String>[];
      var tileFiles = 0;
      for (final file in dartFiles) {
        if (file.path.endsWith('reel_grid_tile.dart')) continue;
        final text = file.readAsStringSync();
        if (!text.contains('ReelGridTile(')) continue;
        tileFiles++;
        if (text.contains('SliverGridDelegateWith') ||
            !text.contains('photoGridDelegate(')) {
          offenders.add(file.path);
        }
      }
      expect(tileFiles, greaterThan(1), reason: 'the scan read the tiles');
      expect(offenders, isEmpty);
    });
  });
}
