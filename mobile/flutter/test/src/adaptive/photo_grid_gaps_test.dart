import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/cover_picker.dart';
import 'package:apparule/src/core/ui/live_tile.dart';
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
import 'package:apparule/src/features/models/data/models_repository_fake.dart';
import 'package:apparule/src/features/models/presentation/models_screen.dart';
import 'package:apparule/src/features/profile/presentation/profile_screen.dart';
import 'package:apparule/src/features/profile/presentation/profile_tiles.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_screen.dart';
import 'package:apparule/src/features/reels/presentation/reel_creator_state.dart';
import 'package:apparule/src/features/shop/data/shop_repository.dart';
import 'package:apparule/src/features/shop/domain/shop.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/rendering.dart' show MatrixUtils, RenderSliverGrid;
import 'package:flutter_riverpod/flutter_riverpod.dart' show ProviderScope;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/boot_app.dart';
import '../../helpers/pump_app.dart';
import 'adaptive_helpers.dart';

/// Every picture grid is one standard (C86): tiles of the Figma `Reel Grid
/// Tile` ratio (129.667 by 172) on one 2 px gap across and down, on every
/// screen and window; only the column count changes. The measures read the
/// drawn picture of each tile on the real screens, never only its cell, so a
/// picture drawn smaller than its cell fails here, and every picture grid on
/// screen is measured where it paints. The source scan fails on any grid,
/// Wrap or Row that draws pictures another way, and on any picture grid of
/// lib that no screen test measures. The one named exemption is the Live
/// Tile card layout ([_liveTileLayouts]).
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
      currency: 'EUR',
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

/// The lib sites (`path:line` of the grid call) whose picture grids the
/// screen tests measured where they paint; the coverage test compares them
/// with every picture grid the source scan finds.
final Set<String> _measuredSites = <String>{};

/// Whether [widget] paints a picture.
bool _paintsPicture(Widget widget) =>
    widget is AppPhoto ||
    widget is Image ||
    widget is RawImage ||
    widget is FadeInImage ||
    (widget is Skeleton &&
        (widget.kind == SkeletonKind.tile ||
            widget.kind == SkeletonKind.media));

/// Whether [picture] sits in a part that is not a picture tile (a face, a
/// Live Tile card) below [grid].
bool _inCardOrFace(Element picture, Element grid) {
  var inside = false;
  picture.visitAncestorElements((e) {
    if (identical(e, grid)) return false;
    if (e.widget is Avatar || e.widget is LiveTile) {
      inside = true;
      return false;
    }
    return true;
  });
  return inside;
}

/// The lib call that built [element] or its nearest ancestor, as
/// `lib/...dart:line`.
String? _libSite(Element element) {
  final root = '${Directory.current.path}/lib/';
  final delegate = InspectorSerializationDelegate(
    service: WidgetInspectorService.instance,
  );
  String? site;
  bool visit(Element e) {
    final location = e.toDiagnosticsNode().toJsonMap(
      delegate,
    )['creationLocation'];
    if (location is Map) {
      final file = '${location['file']}';
      final at = file.indexOf(root);
      if (at >= 0) {
        site = 'lib/${file.substring(at + root.length)}:${location['line']}';
        return false;
      }
    }
    return true;
  }

  if (visit(element)) element.visitAncestorElements(visit);
  return site;
}

Rect _paintedRect(RenderBox box) =>
    MatrixUtils.transformRect(box.getTransformTo(null), Offset.zero & box.size);

/// Measures every picture grid on screen where it paints, whatever builds
/// it: the grid takes [photoGridDelegate]'s one ratio and gap, every cell is
/// one size at that ratio and 2 px from its neighbours both ways, and every
/// picture in a cell fills the cell edge to edge, so padding, an inset or a
/// wrapper inside a cell fails. Returns the lib sites measured.
Set<String> _expectPaintedPictureGrids(
  WidgetTester tester, {
  required String where,
}) {
  final sites = <String>{};
  for (final element in find.byType(SliverGrid).evaluate()) {
    final grid = element.widget as SliverGrid;
    final render = element.renderObject! as RenderSliverGrid;
    final pictures = <Element>[
      for (final p
          in find
              .descendant(
                of: find.byElementPredicate((e) => identical(e, element)),
                matching: find.byWidgetPredicate(_paintsPicture),
              )
              .evaluate())
        if (!_inCardOrFace(p, element)) p,
    ];
    if (pictures.isEmpty) continue;
    final site = _libSite(element);
    expect(site, isNotNull, reason: '$where: the picture grid has a lib site');
    sites.add(site!);
    final at = '$where $site';
    final delegate = grid.gridDelegate;
    expect(
      delegate.runtimeType,
      SliverGridDelegateWithFixedCrossAxisCount,
      reason: '$at: photoGridDelegate',
    );
    delegate as SliverGridDelegateWithFixedCrossAxisCount;
    expect(delegate.mainAxisSpacing, photoGridGap, reason: '$at down');
    expect(delegate.crossAxisSpacing, photoGridGap, reason: '$at across');
    expect(delegate.childAspectRatio, photoGridTileAspect, reason: at);
    expect(delegate.mainAxisExtent, isNull, reason: at);
    final cells = <RenderBox>[];
    for (var c = render.firstChild; c != null; c = render.childAfter(c)) {
      cells.add(c);
    }
    for (final picture in pictures) {
      final box = picture.renderObject! as RenderBox;
      RenderObject cell = box;
      while (!identical(cell.parent, render)) {
        cell = cell.parent!;
      }
      final painted = _paintedRect(box);
      final drawn = _paintedRect(cell as RenderBox);
      for (final (edge, a, b) in <(String, double, double)>[
        ('left', painted.left, drawn.left),
        ('top', painted.top, drawn.top),
        ('right', painted.right, drawn.right),
        ('bottom', painted.bottom, drawn.bottom),
      ]) {
        expect(
          a,
          closeTo(b, _tolerance),
          reason: '$at: ${picture.widget.runtimeType} fills its cell ($edge)',
        );
      }
    }
    final rects = cells.map(_paintedRect).toList()
      ..sort(
        (a, b) =>
            a.top != b.top ? a.top.compareTo(b.top) : a.left.compareTo(b.left),
      );
    for (final r in rects) {
      expect(r.width, closeTo(rects.first.width, _tolerance), reason: at);
      expect(
        r.height,
        closeTo(_standardHeight(r.width), _tolerance),
        reason: at,
      );
    }
    for (var i = 1; i < rects.length; i++) {
      final a = rects[i - 1];
      final b = rects[i];
      if ((b.top - a.top).abs() < _tolerance) {
        expect(
          b.left - a.right,
          closeTo(photoGridGap, _tolerance),
          reason: '$at across',
        );
      } else {
        expect(
          b.top - a.bottom,
          closeTo(photoGridGap, _tolerance),
          reason: '$at down',
        );
      }
    }
  }
  expect(sites, isNotEmpty, reason: '$where: a picture grid was measured');
  _measuredSites.addAll(sites);
  return sites;
}

/// The first read of Discover waits until the test ends: the skeleton.
class _NeverLoadingPosts extends PostRepositoryFake {
  final Completer<void> _never = Completer<void>();

  @override
  Future<ExploreResults> explore({
    String query = '',
    String? tag,
    String? category,
    bool nearMe = false,
  }) async {
    await _never.future;
    return super.explore(
      query: query,
      tag: tag,
      category: category,
      nearMe: nearMe,
    );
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
  // The rows above the grid can fill the first screen: scroll until two rows
  // of tiles are built.
  for (
    var i = 0;
    i < 12 && find.byType(ReelGridTile).evaluate().length < 9;
    i++
  ) {
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -200));
    await tester.pumpAndSettle();
  }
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

/// A connected store with [count] items.
Shop _shopOf(int count) => Shop(
  connected: true,
  storeName: 'Atelier',
  storefrontUrl: 'https://shop.example.com',
  items: <ShopItem>[
    for (var i = 0; i < count; i++)
      ShopItem(
        id: 's$i',
        name: 'Item $i',
        imageUrl: '',
        url: 'https://shop.example.com/shop/$i',
      ),
  ],
);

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
  ReelDraft? reelDraft,
  bool settle = true,
  List<Override> extraOverrides = const <Override>[],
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
      ...extraOverrides,
    ],
  );
  if (reelDraft != null) {
    ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp).first),
    ).read(reelDraftProvider.notifier).draft = reelDraft;
  }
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
/// face in a row or chip.
const Map<String, String> _notPictureTiles = <String, String>{
  'Avatar': "a person's round face in a row or chip",
  'EventRowCard':
      "an event's row card: the date, title and place beside a 56 px "
      'thumbnail, laid in a card grid of Events and a Fashion Week, never a '
      'picture tile',
  'FashionWeekListCard':
      "a fashion week's card: its cover over the name, dates and counts, "
      'laid in a card grid of Fashion Weeks and Runways, never a picture '
      'tile',
};

/// The one exemption from C86, by name: layouts of the Figma `Live Tile`
/// card (282:1715; its badge, viewer count, host chip and title over a
/// scrim; the web LiveTile's twin). It is one 3:4 portrait shape at every
/// width (R34), more or wider columns on a bigger screen, and it is a card
/// row, never the picture grid. Each entry is `path layout` with its reason,
/// and each must be found exactly once; a Live Tile layout anywhere else,
/// or one that also draws a
/// picture tile, fails.
const Map<String, String> _liveTileLayouts = <String, String>{
  'lib/src/features/live_events/presentation/runways_screen.dart Wrap':
      'RunwayTiles: the Runways Live, Upcoming and Replays rows, Live Tiles '
      'across the row in the one 3:4 shape',
  'lib/src/features/feed/presentation/explore_screen.dart Wrap':
      'Discover search Live results: Live Tile cards, 170 wide, 3:4',
  'lib/src/features/live_events/presentation/live_viewer_screen.dart Wrap':
      'Ended viewer pane: the Runways Live Tiles live now and upcoming, two '
      'rows at the Runways tile size (LiveLayout)',
};

/// The marker [_Index.pictures] records for a Live Tile card.
const String _liveTile = 'LiveTile';

/// A route or screen a part opens: what it navigates to, never what it
/// draws.
final RegExp _destination = RegExp(r'(Route|Screen)$');

/// Rows that lay pictures side by side on purpose and are not the picture
/// grid, each with its reason; each holds exactly one such Row, so another
/// picture Row in the same file fails.
const Map<String, String> _pictureRows = <String, String>{
  'lib/src/core/ui/trim_bar.dart':
      "the trim bar film strip: a Reel's frames edge to edge under the "
      'trim handles, a timeline and not a grid',
  'lib/src/features/measurements/presentation/photo_check_screen.dart':
      'the photo check: the front and side captures as two Photo Thumb '
      'parts (photo, pose label and check result) to compare the poses',
  'lib/src/features/orders/presentation/pad/orders_pad.dart':
      'the iPad Orders list across the region: order cards in columns, '
      "each with its look's thumbnail, a card list and not a grid",
  'lib/src/features/measurements/presentation/capture_screen.dart':
      'the measuring step: the front and side photos being measured, side '
      'by side with their pose labels under the line, as the photo check',
  'lib/src/features/body/presentation/your_body_screen.dart':
      "the capture result's body pane with no 3D view yet: the front and "
      'side photos the body is built from, side by side with their labels',
  'lib/src/features/safety/presentation/under_review_screen.dart':
      "the iPad Under Review page in portrait: the item's status beside what "
      'happens next, two columns of one page and not picture cells',
};

/// What a picture is drawn with.
final RegExp _pictureCall = RegExp(
  r'\b(AppPhoto|Image|RawImage|FadeInImage|SkeletonImage|DecorationImage|'
  r'ReelGridTile|AppPhotoSlot)\s*(\.\w+)?\(|SkeletonKind\.(tile|media)\b',
);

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
  /// builds, as a set of the drawing calls found; a Live Tile card is
  /// recorded as [_liveTile] and not followed.
  Set<String> pictures(String path, String text, [Set<String>? seen]) {
    final visited = seen ?? <String>{};
    final found = <String>{
      for (final m in _pictureCall.allMatches(text)) m.group(0)!,
    };
    for (final m in RegExp(r'\b(_?\w+)\s*(?:<[^>(]*>)?\(').allMatches(text)) {
      final name = m.group(1)!;
      if (name == _liveTile) {
        found.add(_liveTile);
        continue;
      }
      // A Skeleton draws a picture only as a tile or media, which the call
      // itself names; its other kinds are bones.
      if (name == 'Skeleton') continue;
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

/// Every grid call: SliverGrid and GridView with any named constructor,
/// and any other `...Grid` or `...GridView` widget (a masonry or aligned
/// grid, the calendar's date grid).
final RegExp _gridOpener = RegExp(
  r'\b(SliverGrid|GridView|[A-Z]\w*Grid(?:View)?)(?:\.\w+)?\(',
);

/// Inside a picture grid's cells, anything that moves or shrinks a picture
/// off its cell edges.
final RegExp _cellInset = RegExp(
  r'\bPadding\(|\bmargin:|EdgeInsets\.(?!zero\b)\w+|\bAspectRatio\(|'
  r'\bFractionallySizedBox\(|\bTransform(?:\.\w+)?\(|\bAlign\(|\bCenter\(',
);

/// The 1-based line of [offset] in [text]; comments are blanked, never
/// removed, so the lines match the file.
int _lineOf(String text, int offset) =>
    '\n'.allMatches(text.substring(0, offset)).length + 1;

/// Every picture grid call of lib by `path:line`, with its text and the
/// pictures it draws; Live Tile layouts are left to [_liveTileLayouts].
Map<String, ({String path, String call, Set<String> pictures})> _pictureGrids(
  List<_Source> sources,
  _Index index,
) => {
  for (final src in sources)
    for (final m in _gridOpener.allMatches(src.text))
      if (src.text.substring(m.start, _close(src.text, m.end - 1) + 1)
          case final call)
        if (index.pictures(src.path, call) case final pictures
            when pictures.isNotEmpty && !_onlyLiveTiles(pictures))
          '${src.path}:${_lineOf(src.text, m.start)}': (
            path: src.path,
            call: call,
            pictures: pictures,
          ),
};

bool _onlyLiveTiles(Set<String> pictures) =>
    pictures.length == 1 && pictures.single == _liveTile;

/// The top-level entries of the list literal [list] (`<Widget>[...]` or
/// `[...]`), or null when it is not a literal.
List<String>? _entries(String list) {
  final open = list.indexOf('[');
  if (open < 0 || list.substring(0, open).contains('(')) return null;
  final end = _close(list, open);
  final entries = <String>[];
  var depth = 0;
  var start = open + 1;
  for (var i = open + 1; i <= end; i++) {
    final c = list[i];
    if (c == '(' || c == '[' || c == '{') depth++;
    if (c == ')' || c == ']' || c == '}') depth--;
    if ((c == ',' && depth == 0) || i == end) {
      final entry = list.substring(start, i).trim();
      if (entry.isNotEmpty) entries.add(entry);
      start = i + 1;
    }
  }
  return entries;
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
        _expectPaintedPictureGrids(tester, where: 'Discover $name');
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
        _expectPaintedPictureGrids(tester, where: 'Discover Looks $name');
        expect(looks.columns, columns);
        await tester.tap(find.text('Reels').first);
        await tester.pumpAndSettle();
        final reels = _expectStandardGrid(
          _tiles(tester),
          where: 'Discover search Reels $name',
        );
        _expectPaintedPictureGrids(tester, where: 'Discover Reels $name');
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
        _expectPaintedPictureGrids(tester, where: 'Discover skeleton $name');
        expect(grid.columns, columns);
        expect(tester.takeException(), isNull);
      });

      testWidgets('profile public: the Shop tab of a connected store', (
        tester,
      ) async {
        await _bootAs(
          tester,
          size,
          _ProfileScreen.public.path,
          persona: ViewerPersona.shopper,
          extraOverrides: <Override>[
            shopProvider.overrideWith((ref, username) async => _shopOf(12)),
          ],
        );
        final on = find.byType(PublicProfileScreen);
        final offered = tester
            .widget<ProfileTabs>(find.byType(ProfileTabs).first)
            .tabs;
        expect(offered, contains(ProfileTab.shop), reason: 'Shop $name');
        await _showTab(tester, ProfileTab.shop);
        final grid = _expectStandardGrid(
          _tiles(tester, on),
          where: 'Profile Shop $name',
        );
        _expectPaintedPictureGrids(tester, where: 'Profile Shop $name');
        expect(grid.columns, 3);
        if (phone) {
          expect(grid.width, closeTo(profileCell, _tolerance));
        }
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
          // The tabs the profile offers: Shop only for a connected store.
          final offered = tester
              .widget<ProfileTabs>(find.byType(ProfileTabs).first)
              .tabs;
          expect(offered, isNot(contains(ProfileTab.shop)));
          for (final tab in offered) {
            await _showTab(tester, tab);
            final grid = _expectStandardGrid(
              _tiles(tester, on),
              where: 'Profile ${screen.name} ${tab.name} $name',
            );
            _expectPaintedPictureGrids(
              tester,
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
        _expectPaintedPictureGrids(tester, where: 'Profile skeleton $name');
        expect(skeleton.columns, 3);
        posts.release();
        await tester.pumpAndSettle();
        final loaded = _expectStandardGrid(
          _tiles(tester),
          where: 'Profile loaded $name',
        );
        _expectPaintedPictureGrids(tester, where: 'Profile loaded $name');
        expect(skeleton.width, closeTo(loaded.width, _tolerance));
      });

      testWidgets('the ad post picker', (tester) async {
        await _bootAs(tester, size, '/ads/new', count: 12);
        _expectStandardGrid(_tiles(tester), where: 'Ad picker $name');
        _expectPaintedPictureGrids(tester, where: 'Ad picker $name');
        await tester.tap(find.byType(ReelGridTile).first);
        await tester.pumpAndSettle();
        final grid = _expectStandardGrid(
          _tiles(tester),
          where: 'Ad picker chosen $name',
        );
        _expectPaintedPictureGrids(tester, where: 'Ad picker chosen $name');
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
        _expectPaintedPictureGrids(tester, where: 'Composer $name');
        expect(grid.columns, 3);
        expect(tester.takeException(), isNull);
      });

      testWidgets('the Reel cover picker', (tester) async {
        // Details opens on a recording; without one it goes to the camera.
        await _bootAs(
          tester,
          size,
          const ReelDetailsRoute().location,
          reelDraft: const ReelDraft(
            poster: 'assets/seed/dev/social/looks/ifeoma-studio-day.jpg',
          ),
        );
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
        _expectPaintedPictureGrids(tester, where: 'Cover picker $name');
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

    test('every grid delegate and grid has one gap on both axes', () {
      var grids = 0;
      final offenders = <String>[];
      final opener = RegExp(
        '(SliverGridDelegateWith\\w+\\(|${_gridOpener.pattern})',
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

    test('a grid that draws pictures is the standard grid, cells edge to '
        'edge', () {
      var grids = 0;
      final offenders = <String>[];
      final liveTiles = <String>[];
      for (final src in sources) {
        for (final m in _gridOpener.allMatches(src.text)) {
          grids++;
          final call = src.text.substring(
            m.start,
            _close(src.text, m.end - 1) + 1,
          );
          final pictures = index.pictures(src.path, call);
          if (_onlyLiveTiles(pictures)) liveTiles.add('${src.path} Grid');
        }
      }
      final pictureGrids = _pictureGrids(sources, index);
      for (final MapEntry(:key, :value) in pictureGrids.entries) {
        final call = value.call;
        final head = call.split('\n').first;
        if (value.pictures.contains(_liveTile)) {
          offenders.add('$key: a Live Tile among picture tiles: $head');
        }
        if (!call.contains('photoGridDelegate(') ||
            call.contains('childAspectRatio') ||
            call.contains('mainAxisExtent') ||
            RegExp(r'gridDelegate:(?!\s*photoGridDelegate\()').hasMatch(call)) {
          offenders.add('$key: not photoGridDelegate: $head');
        }
        final args = _args(call, call.indexOf('('));
        for (final name in <String>[
          'itemBuilder',
          'children',
          'delegate',
          'childrenDelegate',
        ]) {
          final cell = args[name];
          if (cell == null) continue;
          for (final inset in _cellInset.allMatches(cell)) {
            offenders.add('$key: a cell inset ${inset.group(0)} in $name');
          }
        }
      }
      for (final key in liveTiles) {
        offenders.add('$key: a grid of Live Tiles is not a named exemption');
      }
      expect(
        grids,
        greaterThan(pictureGrids.length),
        reason: 'a non-picture grid',
      );
      // Discover browse, Reels and skeleton; profile tabs and skeleton; the
      // ad post picker; the composer; the Reel cover picker.
      expect(
        pictureGrids.length,
        greaterThanOrEqualTo(8),
        reason: 'picture grids',
      );
      expect(offenders, isEmpty);
    });

    test('no Wrap, Table or Flow lays out pictures; Live Tile rows are '
        'named', () {
      var wraps = 0;
      final offenders = <String>[];
      final liveTiles = <String>[];
      final opener = RegExp(r'\b(Wrap|Table|Flow)\(');
      for (final src in sources) {
        for (final m in opener.allMatches(src.text)) {
          wraps++;
          final call = src.text.substring(
            m.start,
            _close(src.text, m.end - 1) + 1,
          );
          final pictures = index.pictures(src.path, call);
          if (pictures.isEmpty) continue;
          final key = '${src.path} ${m.group(1)}';
          if (_onlyLiveTiles(pictures) && _liveTileLayouts.containsKey(key)) {
            liveTiles.add(key);
          } else {
            offenders.add('$key line ${_lineOf(src.text, m.start)}: $pictures');
          }
        }
      }
      expect(wraps, greaterThan(10), reason: 'the scan read the wraps');
      expect(offenders, isEmpty);
      expect(
        liveTiles..sort(),
        _liveTileLayouts.keys.toList()..sort(),
        reason: 'every named Live Tile layout is real, each found once',
      );
    });

    test('no Row lays out picture cells', () {
      var rows = 0;
      final strips = <String>[];
      final offenders = <String>[];
      for (final src in sources) {
        for (final m in RegExp(r'\bRow\(').allMatches(src.text)) {
          rows++;
          final row = src.text.substring(
            m.start,
            _close(src.text, m.end - 1) + 1,
          );
          final children = _args(row, 3)['children'];
          if (children == null) continue;
          final entries = _entries(children);
          var pictureCells = 0;
          var liveCells = 0;
          var repeated = false;
          final drawn = <Set<String>>[];
          for (final entry in entries ?? <String>[children]) {
            // A cell, whatever wraps its picture: Expanded, Padding,
            // ClipRRect, AspectRatio or a private tile widget.
            final pictures = index.pictures(src.path, entry);
            if (pictures.isEmpty) continue;
            final many =
                entries == null ||
                entry.startsWith('for ') ||
                entry.startsWith('for(') ||
                entry.startsWith('...');
            if (_onlyLiveTiles(pictures)) {
              liveCells += many ? 2 : 1;
            } else {
              pictureCells++;
              drawn.add(pictures);
              repeated = repeated || many;
            }
          }
          final at = '${src.path} line ${_lineOf(src.text, m.start)}';
          if (liveCells > 1) {
            offenders.add('$at: a Row of Live Tiles is not a named exemption');
          }
          if (pictureCells < 2 && !repeated) continue;
          if (_pictureRows.containsKey(src.path)) {
            strips.add(src.path);
          } else {
            offenders.add('$at: ${row.split('\n').first} $drawn');
          }
        }
      }
      expect(rows, greaterThan(50), reason: 'the scan read the rows');
      expect(offenders, isEmpty);
      expect(
        strips..sort(),
        _pictureRows.keys.toList()..sort(),
        reason: 'every named picture Row is real, one per file',
      );
    });

    test('every part that is not a picture tile is real and draws one', () {
      for (final MapEntry(:key, :value) in <String, String>{
        ..._notPictureTiles,
        _liveTile: 'the Live Tile card',
      }.entries) {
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

  group('the model grids', () {
    for (final size in _windows) {
      testWidgets('Models grid at ${_name(size)}', (tester) async {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpApp(
          const ModelsScreen(),
          reducedMotion: true,
          modelsRepository: ModelsRepositoryFake(),
        );
        await tester.pumpAndSettle();
        _expectPaintedPictureGrids(tester, where: 'Models ${_name(size)}');
        expect(tester.takeException(), isNull);
      });
    }
  });

  // Runs after every screen test above: each picture grid of lib must have
  // been measured where it paints by one of them.
  group('picture grid coverage', () {
    test('every picture grid of lib is measured on a screen', () {
      final sources = _libSources();
      final grids = _pictureGrids(sources, _Index(sources)).keys.toSet();
      expect(grids, isNotEmpty);
      expect(
        grids.difference(_measuredSites),
        isEmpty,
        reason: 'a picture grid no screen test measures',
      );
      expect(
        _measuredSites.difference(grids),
        isEmpty,
        reason: 'a measured grid the source scan missed',
      );
    });
  });
}
