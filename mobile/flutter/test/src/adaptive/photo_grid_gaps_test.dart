import 'dart:async';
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
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/explore_results.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/profile/presentation/profile_tiles.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/boot_app.dart';
import '../../helpers/pump_app.dart';
import 'adaptive_helpers.dart';

/// Every picture grid is one standard: tiles of the Figma `Reel Grid Tile`
/// ratio (129.667 by 172) on one 2 px gap across and down, on every screen
/// and window; only the column count changes. The measures read the drawn
/// picture of each tile, never only its cell, so a picture drawn smaller
/// than its cell fails here.
const List<Size> _windows = <Size>[
  Size(360, 800),
  Size(393, 852),
  Size(430, 932),
  Size(744, 1133),
  Size(834, 1194),
  Size(1133, 744),
  Size(1024, 1366),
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

/// The rect of every picture grid skeleton tile, as its own cell.
List<({Rect cell, Rect picture})> _skeletonTiles(WidgetTester tester) {
  final tiles = find.byWidgetPredicate(
    (w) => w is Skeleton && w.kind == SkeletonKind.tile,
  );
  return <({Rect cell, Rect picture})>[
    for (var i = 0; i < tiles.evaluate().length; i++)
      (cell: tester.getRect(tiles.at(i)), picture: tester.getRect(tiles.at(i))),
  ];
}

/// The standard tile height for a cell [width] wide.
double _standardHeight(double width) => width / photoGridTileAspect;

/// Asserts the picture rects form the standard grid: each fills its cell at
/// the one ratio, and the gaps across and down are all [photoGridGap].
/// Returns the column count and the cell width.
({int columns, double width}) _expectStandardGrid(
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
    expect(
      t.picture.height,
      closeTo(_standardHeight(t.picture.width), _tolerance),
      reason: '$where tile $i is 129.667 by 172 in ratio',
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
  for (var i = 0; i + columns < tiles.length; i++) {
    expect(
      tiles[i + columns].picture.left,
      closeTo(tiles[i].picture.left, _tolerance),
      reason: '$where: columns align',
    );
    expect(
      tiles[i].picture.width,
      closeTo(tiles.first.picture.width, _tolerance),
      reason: '$where: one tile size',
    );
  }
  return (columns: columns, width: tiles.first.picture.width);
}

/// The first read of Discover waits until the test ends: the skeleton.
class _NeverLoadingPosts extends PostRepositoryFake {
  final Completer<void> _never = Completer<void>();

  @override
  Future<ExploreResults> explore({
    String query = '',
    String? tag,
    bool nearMe = false,
  }) async {
    await _never.future;
    return super.explore(query: query, tag: tag, nearMe: nearMe);
  }
}

Future<void> _bootDiscover(
  WidgetTester tester,
  Size size, {
  PostRepositoryFake? posts,
}) async {
  useWindow(tester, size);
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    settle: posts == null,
    postRepository: posts,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
  );
  routerOf(tester).go('/discover');
  if (posts == null) {
    await tester.pumpAndSettle();
  } else {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
}

Future<void> _openDiscover(WidgetTester tester, Size size) async {
  await _bootDiscover(tester, size);
  await tester.drag(find.byType(ReelGridTile).first, const Offset(0, -250));
  await tester.pumpAndSettle();
}

Future<void> _search(WidgetTester tester, Size size, String query) async {
  await _bootDiscover(tester, size);
  await tester.enterText(find.byType(TextField), query);
  await tester.testTextInput.receiveAction(TextInputAction.search);
  await tester.pumpAndSettle();
}

List<ProfileTileData> _tabTiles(ProfileTab tab) => <ProfileTileData>[
  for (var i = 0; i < 30; i++)
    ProfileTileData(
      id: '${tab.name}$i',
      image: null,
      label: '${tab.name} $i',
      reel: tab == ProfileTab.reels,
      views: tab == ProfileTab.reels ? '1.2K' : null,
      reposted: tab == ProfileTab.reposts,
    ),
];

Future<void> _pumpProfileGrid(
  WidgetTester tester,
  Size size, {
  required ProfileTab tab,
  required bool loading,
}) async {
  useWindow(tester, size);
  final windowClass = WindowClass.of(size);
  await tester.pumpApp(
    reducedMotion: true,
    overrides: <Override>[
      profileTilesProvider.overrideWith((ref, key) async => _tabTiles(key.tab)),
    ],
    AdaptiveFrame(
      spec: adaptiveSpecFor('/profile', windowClass),
      platform: AppPlatform.ios,
      rail: const SizedBox.shrink(),
      child: CustomScrollView(
        slivers: <Widget>[
          if (loading)
            const ProfileTilesSkeleton()
          else
            ProfileTabSliver(
              username: 'iyabo.asooke',
              tab: tab,
              looks: _posts(),
              own: false,
              shopperLooksAreSaved: false,
            ),
        ],
      ),
    ),
  );
  await tester.pump();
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
};

/// Grids that are not picture grids, each with its reason. A grid of post
/// or Reel pictures never belongs here.
const Map<String, String> _notPictureGrids = <String, String>{
  'lib/src/core/ui/calendar_day.dart': 'the month calendar: seven day cells',
  'lib/src/features/ads/presentation/ads_create_screen.dart':
      'the ad post picker: rounded choice cards with an accent frame',
};

void main() {
  group('photoGridDelegate', () {
    test('one tile ratio and one gap on both axes', () {
      for (final columns in <int>[3, 4]) {
        final delegate = photoGridDelegate(columns: columns);
        expect(delegate.crossAxisCount, columns);
        expect(delegate.mainAxisSpacing, photoGridGap);
        expect(delegate.crossAxisSpacing, photoGridGap);
        expect(delegate.childAspectRatio, photoGridTileAspect);
        expect(delegate.mainAxisExtent, isNull);
      }
      expect(photoGridGap, 2);
      expect(photoGridTileAspect, closeTo(129.667 / 172, 1e-9));
    });
  });

  for (final size in _windows) {
    final name = _name(size);
    final columns = size.width >= WindowClass.expandedMin ? 4 : 3;
    final cell = (size.width - (columns - 1) * photoGridGap) / columns;
    group('the picture grid standard at $name', () {
      testWidgets('Discover browse grid', (tester) async {
        await _openDiscover(tester, size);
        final grid = _expectStandardGrid(
          _tiles(tester),
          where: 'Discover $name',
        );
        expect(grid.columns, columns, reason: 'Discover $name columns');
        expect(tester.takeException(), isNull);
      }, variant: TargetPlatformVariant.mobile());

      testWidgets('Discover search Looks and Reels grids', (tester) async {
        await _search(tester, size, 'a');
        final looks = _expectStandardGrid(
          _tiles(tester),
          where: 'Discover search $name',
        );
        expect(looks.columns, columns);
        await tester.tap(find.text('Reels').first);
        await tester.pumpAndSettle();
        final reels = _tiles(tester);
        expect(reels, isNotEmpty, reason: 'Discover Reels $name built');
        for (final t in reels) {
          expect(
            t.picture.height,
            closeTo(_standardHeight(t.picture.width), _tolerance),
            reason: 'Discover Reels $name ratio',
          );
          expect(
            t.picture.width,
            closeTo(looks.width, _tolerance),
            reason: 'Discover Reels $name tile matches the Looks tile',
          );
        }
        expect(tester.takeException(), isNull);
      });

      testWidgets('Discover skeleton grid', (tester) async {
        await _bootDiscover(tester, size, posts: _NeverLoadingPosts());
        final grid = _expectStandardGrid(
          _skeletonTiles(tester),
          where: 'Discover skeleton $name',
        );
        expect(grid.columns, columns);
        expect(tester.takeException(), isNull);
      });

      for (final tab in ProfileTab.values) {
        testWidgets('profile ${tab.name} grid', (tester) async {
          await _pumpProfileGrid(tester, size, tab: tab, loading: false);
          final grid = _expectStandardGrid(
            _tiles(tester),
            where: 'Profile ${tab.name} $name',
          );
          expect(grid.columns, 3);
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('profile skeleton shares the loaded geometry', (
        tester,
      ) async {
        await _pumpProfileGrid(
          tester,
          size,
          tab: ProfileTab.looks,
          loading: true,
        );
        final skeleton = _expectStandardGrid(
          _skeletonTiles(tester),
          where: 'Profile skeleton $name',
        );
        await _pumpProfileGrid(
          tester,
          size,
          tab: ProfileTab.looks,
          loading: false,
        );
        final loaded = _tiles(tester);
        expect(skeleton.width, closeTo(loaded[0].picture.width, _tolerance));
      });

      if (size.width < WindowClass.mediumMin) {
        testWidgets('a phone tile is the same size on Discover and profile', (
          tester,
        ) async {
          await _openDiscover(tester, size);
          final discover = _tiles(tester).first.picture;
          await _pumpProfileGrid(
            tester,
            size,
            tab: ProfileTab.looks,
            loading: false,
          );
          final profile = _tiles(tester).first.picture;
          expect(discover.width, closeTo(cell, _tolerance));
          expect(profile.width, closeTo(discover.width, _tolerance));
          expect(profile.height, closeTo(discover.height, _tolerance));
        });
      }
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

    test('a picture grid is built with photoGridDelegate alone', () {
      final offenders = <String>[];
      var tileFiles = 0;
      for (final file in dartFiles) {
        if (file.path.endsWith('reel_grid_tile.dart')) continue;
        final text = file.readAsStringSync();
        if (!text.contains('ReelGridTile(') &&
            !text.contains('SkeletonKind.tile)')) {
          continue;
        }
        tileFiles++;
        if (text.contains('SliverGridDelegateWith') ||
            text.contains('childAspectRatio') ||
            text.contains('mainAxisExtent') ||
            !text.contains('photoGridDelegate(')) {
          offenders.add(file.path);
        }
      }
      expect(tileFiles, greaterThan(2), reason: 'the scan read the tiles');
      expect(offenders, isEmpty);
    });

    test('every grid in the app is a picture grid or listed with a reason', () {
      final opener = RegExp(r'\b(SliverGrid|GridView(?:\.\w+)?)\(');
      var grids = 0;
      final offenders = <String>[];
      for (final file in dartFiles) {
        final text = file.readAsStringSync();
        for (final m in opener.allMatches(text)) {
          grids++;
          final call = text.substring(m.start, _close(text, m.end - 1) + 1);
          if (call.contains('photoGridDelegate(')) continue;
          if (_notPictureGrids.containsKey(file.path)) continue;
          offenders.add('${file.path}: ${m.group(1)}');
        }
      }
      expect(grids, greaterThan(4), reason: 'the scan read the grids');
      expect(offenders, isEmpty);
    });

    test('no screen sizes a picture tile by hand', () {
      final offenders = <String>[];
      final pattern = RegExp(
        r'discoverTileHeight|profileTileAspect|tileAspect\b|photoGridCellWidth'
        r'|tileHeight:',
      );
      for (final file in dartFiles) {
        final text = file.readAsStringSync();
        for (final m in pattern.allMatches(text)) {
          offenders.add('${file.path}: ${m.group(0)}');
        }
      }
      expect(offenders, isEmpty);
    });
  });
}
