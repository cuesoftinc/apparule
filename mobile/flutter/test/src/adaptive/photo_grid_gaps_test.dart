import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/cover_picker.dart';
import 'package:apparule/src/core/ui/profile_tabs.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/core/ui/ui_kit.dart' show AppPhoto, AppTapArea;
import 'package:apparule/src/features/ads/data/ads_repository_fake.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/explore_results.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/domain/user_summary.dart';
import 'package:apparule/src/features/profile/presentation/profile_screen.dart';
import 'package:apparule/src/features/profile/presentation/profile_tiles.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';

/// Every picture grid is one standard (C86): tiles of the Figma `Reel Grid
/// Tile` ratio (129.667 by 172) on one 2 px gap across and down, on every
/// screen and window; only the column count changes. The measures read the
/// drawn picture of each tile on the real screens, never only its cell, so a
/// picture drawn smaller than its cell fails here; the source scan fails on
/// any grid, Wrap or Row of Expanded that draws pictures another way.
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

List<Post> _posts([int count = 60]) => <Post>[
  for (var i = 0; i < count; i++)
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
List<({Rect cell, Rect picture})> _tiles(WidgetTester tester, [Finder? scope]) {
  final tiles = scope == null
      ? find.byType(ReelGridTile)
      : find.descendant(of: scope, matching: find.byType(ReelGridTile));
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
  int minRows = 2,
}) {
  expect(tiles.length, greaterThan(minRows == 1 ? 1 : 3), reason: where);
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
    for (var i = 0; i < tiles.length; i += columns) tiles[i].picture,
  ];
  expect(rows.length, greaterThanOrEqualTo(minRows), reason: '$where: rows');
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

/// Every account has [count] looks and as many saved looks.
class _ManyPosts extends PostRepositoryFake {
  _ManyPosts(this.count);

  final int count;

  @override
  Future<List<Post>> postsBy(String username) async => _posts(count);

  @override
  Future<List<Post>> savedPosts() async => _posts(count);
}

/// The signed-in profile loads only once [release]d: until then its
/// followers are held, so the profile screen shows its skeleton.
class _HeldProfile extends _ManyPosts {
  _HeldProfile() : super(30);

  final Completer<void> _held = Completer<void>();

  void release() => _held.complete();

  @override
  Future<List<UserSummary>> followersOf(String username) async {
    await _held.future;
    return super.followersOf(username);
  }
}

/// Boots the app as [persona] with [count] looks per account and every
/// other profile tab at 30 tiles, then opens [path].
Future<void> _bootAs(
  WidgetTester tester,
  Size size,
  String path, {
  ViewerPersona persona = ViewerPersona.designer,
  int count = 30,
  PostRepositoryFake? posts,
  bool settle = true,
}) async {
  useWindow(tester, size);
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    settle: settle,
    viewerPersona: persona,
    preferences: <String, Object>{'capture_guide_seen': true},
    postRepository: posts ?? _ManyPosts(count),
    adsRepository: AdsRepositoryFake(viewer: persona.username),
    earningsRepository: EarningsRepositoryFake(
      viewer: persona.username,
      resolveDelay: Duration.zero,
    ),
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    overrides: <Override>[
      profileTilesProvider.overrideWith((ref, key) async => _tabTiles(key.tab)),
    ],
  );
  routerOf(tester).go(path);
  if (settle) {
    await tester.pumpAndSettle();
  } else {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }
}

/// Shows [tab] on the profile screen on view.
Future<void> _showTab(WidgetTester tester, ProfileTab tab) async {
  tester.widget<ProfileTabs>(find.byType(ProfileTabs).first).onSelect(tab);
  await tester.pumpAndSettle();
}

/// The real profile screens the four tabs render on.
enum _ProfileScreen {
  /// The designer's own profile; on expanded windows the looks pane beside
  /// the header.
  designerOwn('/profile', ViewerPersona.designer, ProfileScreen),

  /// A shopper's own profile, whose Looks tab lists the saved looks.
  shopperSaved('/profile', ViewerPersona.shopper, ProfileScreen),

  /// Another account's public profile.
  public('/profile/iyabo.asooke', ViewerPersona.shopper, PublicProfileScreen);

  const _ProfileScreen(this.path, this.persona, this.screen);

  final String path;
  final ViewerPersona persona;
  final Type screen;
}

/// The composer's picked photos and its add tile, as cells.
List<({Rect cell, Rect picture})> _composerCells(WidgetTester tester) {
  final cells = find.descendant(
    of: find.byType(GridView),
    matching: find.byWidgetPredicate(
      (w) => <String>{'_MediaTile', '_AddTile'}.contains('${w.runtimeType}'),
    ),
  );
  return <({Rect cell, Rect picture})>[
    for (var i = 0; i < cells.evaluate().length; i++)
      (
        cell: tester.getRect(cells.at(i)),
        picture: switch (find.descendant(
          of: cells.at(i),
          matching: find.byType(Image),
        )) {
          final image when image.evaluate().isNotEmpty => tester.getRect(
            image.first,
          ),
          _ => tester.getRect(cells.at(i)),
        },
      ),
  ];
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

/// A Dart file of lib without its comments.
typedef _Source = ({String path, String text});

String _uncommented(String text) =>
    text.replaceAll(RegExp(r'(?<!:)//[^\n]*'), '');

/// Parts that carry a picture but are not picture tiles: a person's round
/// face, and the Live Tile card (Figma `Live Tile` 282:1715, 170 by 260 with
/// its badge, viewer count, host chip and title over a scrim, the web
/// LiveTile's twin). A grid of either is a card or chip layout.
const Map<String, String> _notPictureTiles = <String, String>{
  'Avatar': 'a person\'s round face in a row or chip',
  'LiveTile': 'the Live Tile card: badge, count, host chip and title',
};

/// A route or screen a part opens: what it navigates to, never what it
/// draws.
final RegExp _destination = RegExp(r'(Route|Screen)$');

/// Rows that lay pictures edge to edge on purpose, each with its reason.
const Map<String, String> _pictureStrips = <String, String>{
  'lib/src/core/ui/trim_bar.dart':
      'the trim bar film strip: a Reel\'s frames edge to edge under the '
      'trim handles, a timeline and not a grid',
};

/// What a picture is drawn with.
final RegExp _pictureCall = RegExp(
  r'\b(AppPhoto|Image|RawImage|FadeInImage|SkeletonImage|DecorationImage|'
  r'ReelGridTile|AppPhotoSlot)\s*(\.\w+)?\(|SkeletonKind\.(tile|media)\b',
);

/// Whether a widget expression is itself a picture.
bool _isPicture(String child) {
  final expression = child.replaceFirst(RegExp(r'^const\s+'), '');
  if (expression.startsWith('Skeleton(')) {
    return RegExp(r'SkeletonKind\.(tile|media)\b').hasMatch(expression);
  }
  return _pictureCall.matchAsPrefix(expression) != null;
}

/// Every class and every widget-returning function of lib, by name; a
/// private name is kept per file.
class _Index {
  _Index(this.sources) {
    final opener = RegExp(r'\bclass\s+(\w+)[^{;]*\{');
    final function = RegExp(r'\n(\s*)(?:static\s+)?Widget\??\s+(\w+)\s*\(');
    for (final src in sources) {
      for (final m in opener.allMatches(src.text)) {
        final end = _close(src.text, m.end - 1);
        _add(src.path, m.group(1)!, src.text.substring(m.start, end + 1));
      }
      for (final m in function.allMatches(src.text)) {
        final name = m.group(2)!;
        if (m.group(1)!.isNotEmpty && !name.startsWith('_')) continue;
        final open = m.end - 1;
        final paramsEnd = _close(src.text, open);
        final rest = src.text.substring(paramsEnd + 1);
        final arrow = rest.indexOf('=>');
        final brace = rest.indexOf('{');
        final int bodyEnd;
        if (arrow >= 0 && (brace < 0 || arrow < brace)) {
          bodyEnd = paramsEnd + 1 + rest.indexOf(';\n', arrow);
        } else {
          bodyEnd = _close(src.text, paramsEnd + 1 + brace);
        }
        _add(src.path, name, src.text.substring(m.start, bodyEnd + 1));
      }
    }
  }

  final List<_Source> sources;
  final Map<String, _Source> _parts = <String, _Source>{};

  void _add(String path, String name, String text) {
    final key = name.startsWith('_') ? '$path#$name' : name;
    _parts[key] = (path: path, text: '${_parts[key]?.text ?? ''}$text');
  }

  _Source? _lookup(String path, String name) =>
      _parts['$path#$name'] ?? _parts[name];

  /// The pictures [text] of [path] draws, itself or through the parts it
  /// builds, as a set of the drawing calls found.
  Set<String> pictures(String path, String text, [Set<String>? seen]) {
    final visited = seen ?? <String>{};
    final found = <String>{
      for (final m in _pictureCall.allMatches(text)) m.group(0)!,
    };
    for (final m in RegExp(r'\b(_?\w+)\s*(?:<[^>(]*>)?\(').allMatches(text)) {
      final name = m.group(1)!;
      if (_notPictureTiles.containsKey(name) || _destination.hasMatch(name)) {
        continue;
      }
      if (!visited.add(name.startsWith('_') ? '$path#$name' : name)) continue;
      final part = _lookup(path, name);
      if (part == null) continue;
      found.addAll(pictures(part.path, part.text, visited));
    }
    return found;
  }
}

List<_Source> _libSources() => <_Source>[
  for (final entity in Directory('lib').listSync(recursive: true))
    if (entity is File &&
        entity.path.endsWith('.dart') &&
        !entity.path.endsWith('.g.dart') &&
        !entity.path.endsWith('.freezed.dart'))
      (path: entity.path, text: _uncommented(entity.readAsStringSync())),
];

/// Every call of [opener] in [src], as its full text.
Iterable<String> _calls(_Source src, RegExp opener) sync* {
  for (final m in opener.allMatches(src.text)) {
    yield src.text.substring(m.start, _close(src.text, m.end - 1) + 1);
  }
}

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
    final phone = size.width < WindowClass.mediumMin;
    final expanded = size.width >= WindowClass.expandedMin;
    // A phone grid spans the window: Discover and profile tiles are one size.
    final cell = (size.width - (columns - 1) * photoGridGap) / columns;
    final profileCell = (size.width - 2 * photoGridGap) / 3;
    group('the picture grid standard at $name', () {
      testWidgets('Discover browse grid', (tester) async {
        await _openDiscover(tester, size);
        final grid = _expectStandardGrid(
          _tiles(tester),
          where: 'Discover $name',
        );
        expect(grid.columns, columns, reason: 'Discover $name columns');
        if (phone) {
          expect(grid.width, closeTo(cell, _tolerance), reason: 'full width');
        }
        expect(tester.takeException(), isNull);
      }, variant: TargetPlatformVariant.mobile());

      testWidgets('Discover search Looks and Reels grids', (tester) async {
        await _search(tester, size, 'a');
        final looks = _expectStandardGrid(
          _tiles(tester),
          where: 'Discover search Looks $name',
        );
        expect(looks.columns, columns);
        await tester.tap(find.text('Reels').first);
        await tester.pumpAndSettle();
        final reels = _expectStandardGrid(
          _tiles(tester),
          where: 'Discover search Reels $name',
        );
        expect(reels.columns, columns);
        expect(
          reels.width,
          closeTo(looks.width, _tolerance),
          reason: 'Discover Reels $name tile matches the Looks tile',
        );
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

      for (final screen in _ProfileScreen.values) {
        testWidgets('profile ${screen.name}: every tab', (tester) async {
          await _bootAs(tester, size, screen.path, persona: screen.persona);
          final on = find.byType(screen.screen);
          expect(on, findsOneWidget, reason: '${screen.name} $name shown');
          final sliver = tester.widget<ProfileTabSliver>(
            find.byType(ProfileTabSliver),
          );
          expect(
            sliver.shopperLooksAreSaved,
            screen == _ProfileScreen.shopperSaved,
            reason: '${screen.name} $name: Looks are the saved looks',
          );
          if (screen != _ProfileScreen.public) {
            expect(
              find.byWidgetPredicate((w) => '${w.runtimeType}' == '_OwnPanes'),
              expanded ? findsOneWidget : findsNothing,
              reason: '${screen.name} $name: the looks pane beside the header',
            );
          }
          for (final tab in ProfileTab.values) {
            await _showTab(tester, tab);
            final grid = _expectStandardGrid(
              _tiles(tester, on),
              where: 'Profile ${screen.name} ${tab.name} $name',
            );
            expect(grid.columns, 3);
            if (phone) {
              expect(
                grid.width,
                closeTo(profileCell, _tolerance),
                reason: 'full width',
              );
            }
          }
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('profile skeleton shares the loaded geometry', (
        tester,
      ) async {
        final posts = _HeldProfile();
        await _bootAs(tester, size, '/profile', posts: posts, settle: false);
        final skeleton = _expectStandardGrid(
          _skeletonTiles(tester),
          where: 'Profile skeleton $name',
        );
        expect(skeleton.columns, 3);
        posts.release();
        await tester.pumpAndSettle();
        final loaded = _expectStandardGrid(
          _tiles(tester),
          where: 'Profile loaded $name',
        );
        expect(skeleton.width, closeTo(loaded.width, _tolerance));
      });

      testWidgets('the ad post picker', (tester) async {
        await _bootAs(tester, size, '/ads/new', count: 12);
        _expectStandardGrid(_tiles(tester), where: 'Ad picker $name');
        await tester.tap(find.byType(ReelGridTile).first);
        await tester.pumpAndSettle();
        final grid = _expectStandardGrid(
          _tiles(tester),
          where: 'Ad picker chosen $name',
        );
        expect(grid.columns, 3);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the composer photo grid', (tester) async {
        await _bootAs(tester, size, const ComposerRoute().location);
        await tester.tap(find.text('Add Photos'));
        await tester.pumpAndSettle();
        final grid = _expectStandardGrid(
          _composerCells(tester),
          where: 'Composer $name',
        );
        expect(grid.columns, 3);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the Reel cover picker', (tester) async {
        await _bootAs(tester, size, const ReelDetailsRoute().location);
        final picker = find.byType(CoverPicker);
        final cells = find.descendant(
          of: picker,
          matching: find.byType(AppTapArea),
        );
        final tiles = <({Rect cell, Rect picture})>[
          for (var i = 0; i < cells.evaluate().length; i++)
            (
              cell: tester.getRect(cells.at(i)),
              picture: switch (find.descendant(
                of: cells.at(i),
                matching: find.byType(AppPhoto),
              )) {
                final photo when photo.evaluate().isNotEmpty => tester.getRect(
                  photo.first,
                ),
                _ => tester.getRect(cells.at(i)),
              },
            ),
        ];
        final grid = _expectStandardGrid(
          tiles,
          where: 'Cover picker $name',
          minRows: 1,
        );
        expect(
          grid.columns,
          math.min(
            tiles.length,
            CoverPicker.columnsFor(tester.getSize(picker).width),
          ),
        );
        expect(tester.takeException(), isNull);
      });
    });
  }

  group('grid source lock', () {
    final sources = _libSources();
    final index = _Index(sources);

    test('every grid delegate and GridView has one gap on both axes', () {
      var grids = 0;
      final offenders = <String>[];
      final opener = RegExp(
        r'(SliverGridDelegateWith\w+|GridView(?:\.\w+)?)\(',
      );
      for (final src in sources) {
        for (final m in opener.allMatches(src.text)) {
          final args = _args(src.text, m.end - 1);
          grids++;
          final main = args['mainAxisSpacing'] ?? '0';
          final cross = args['crossAxisSpacing'] ?? '0';
          if (main != cross) offenders.add('${src.path}: $main vs $cross');
        }
      }
      expect(grids, greaterThan(2), reason: 'the scan read the grids');
      expect(offenders, isEmpty);
    });

    test('a grid that draws pictures is built with photoGridDelegate', () {
      final opener = RegExp(r'\b(SliverGrid|GridView(?:\.\w+)?)\(');
      var grids = 0;
      var pictureGrids = 0;
      final offenders = <String>[];
      for (final src in sources) {
        for (final call in _calls(src, opener)) {
          grids++;
          if (index.pictures(src.path, call).isEmpty) continue;
          pictureGrids++;
          if (!call.contains('photoGridDelegate(') ||
              call.contains('childAspectRatio') ||
              call.contains('mainAxisExtent')) {
            offenders.add('${src.path}: ${call.split('\n').first}');
          }
        }
      }
      expect(grids, greaterThan(pictureGrids), reason: 'a non-picture grid');
      // Discover Looks, Reels and skeleton; profile tabs and skeleton; the
      // ad post picker; the composer; the Reel cover picker.
      expect(pictureGrids, greaterThanOrEqualTo(8), reason: 'picture grids');
      expect(offenders, isEmpty);
    });

    test('no Wrap lays out pictures', () {
      var wraps = 0;
      final offenders = <String>[];
      for (final src in sources) {
        for (final call in _calls(src, RegExp(r'\bWrap\('))) {
          wraps++;
          final pictures = index.pictures(src.path, call);
          if (pictures.isNotEmpty) offenders.add('${src.path}: $pictures');
        }
      }
      expect(wraps, greaterThan(10), reason: 'the scan read the wraps');
      expect(offenders, isEmpty);
    });

    test('no Row of Expanded lays out pictures', () {
      var rows = 0;
      var strips = 0;
      final offenders = <String>[];
      final cell = RegExp(r'\b(Expanded|Flexible)\(');
      for (final src in sources) {
        for (final row in _calls(src, RegExp(r'\bRow\('))) {
          rows++;
          // A cell whose child is itself a picture.
          final pictures = <String>[
            for (final m in cell.allMatches(row))
              if (_isPicture(_args(row, m.end - 1)['child'] ?? '')) m.group(0)!,
          ];
          final grid =
              pictures.length > 1 ||
              (pictures.isNotEmpty && row.contains('for ('));
          if (!grid) continue;
          if (_pictureStrips.containsKey(src.path)) {
            strips++;
          } else {
            offenders.add('${src.path}: ${row.split('\n').first}');
          }
        }
      }
      expect(rows, greaterThan(50), reason: 'the scan read the rows');
      expect(strips, _pictureStrips.length, reason: 'every strip is real');
      expect(offenders, isEmpty);
    });

    test('every part that is not a picture tile is real and draws one', () {
      for (final MapEntry(:key, :value) in _notPictureTiles.entries) {
        final part = index._lookup('', key);
        expect(part, isNotNull, reason: '$key is a part of lib');
        expect(
          index.pictures(part!.path, part.text),
          isNotEmpty,
          reason: '$key ($value) draws a picture, or it needs no entry',
        );
      }
    });

    test('no screen sizes a picture tile by hand', () {
      final offenders = <String>[];
      final pattern = RegExp(
        r'discoverTileHeight|profileTileAspect|tileAspect\b|photoGridCellWidth'
        '|tileHeight:',
      );
      for (final src in sources) {
        for (final m in pattern.allMatches(src.text)) {
          offenders.add('${src.path}: ${m.group(0)}');
        }
      }
      expect(offenders, isEmpty);
    });
  });
}
