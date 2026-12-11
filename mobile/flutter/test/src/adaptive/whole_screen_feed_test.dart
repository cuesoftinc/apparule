import 'dart:async';
import 'dart:typed_data';

import 'package:apparule/src/core/theme/theme_extensions.dart';
import 'package:apparule/src/core/ui/app_shell.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/core/ui/media_action.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart' show ReelGridTile;
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/features/ads/domain/ads_models.dart';
import 'package:apparule/src/features/ads/presentation/ad_sheets.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/data/body_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/feed/data/feed_repository.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/explore_results.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/explore_filter_sheet.dart';
import 'package:apparule/src/features/feed/presentation/explore_filters.dart';
import 'package:apparule/src/features/feed/presentation/feed_page_layout.dart';
import 'package:apparule/src/features/feed/presentation/home_side_column.dart';
import 'package:apparule/src/features/feed/presentation/post_options_sheet.dart';
import 'package:apparule/src/features/feed/presentation/social_sheets.dart';
import 'package:apparule/src/features/measurements/presentation/create_chooser.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository_fake.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_body_stage.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_screen.dart';
import 'package:flutter/rendering.dart' show OffsetLayer, RenderBox;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scaffold, Theme;
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';
import 'whole_screen.dart';

/// The C84 lock for the feed and discovery family, at the six iPad windows
/// of [_sizes]. Pages (Home, Discover, Explore results, a post, its comments,
/// Under Review, Try On) fill the window: no blank band at either side (the
/// band rule of [expectWholeScreen]) and no large empty block inside the
/// page ([_expectNoBlankBlock]). Their Loading, Empty, Error and No Access
/// states sit on a page that spans the region beside the rail, centred in it
/// ([_expectCentredState]). Every sheet opens over a page that fills the
/// window, as a card centred on the whole window, with its scrim dimming the
/// rail and every edge of the window ([_expectSheet]).

/// The iPad windows: the mini, the 11 inch (820 x 1180) and the 12.9 inch,
/// each in portrait and landscape.
const List<({String name, Size size})> _sizes = <({String name, Size size})>[
  (name: '744x1133', size: Size(744, 1133)),
  (name: '1133x744', size: Size(1133, 744)),
  (name: '820x1180', size: Size(820, 1180)),
  (name: '1180x820', size: Size(1180, 820)),
  (name: '1024x1366', size: Size(1024, 1366)),
  (name: '1366x1024', size: Size(1366, 1024)),
];

/// What the feed fake answers.
enum _Feed { loaded, loading, empty, error }

class _StateFeed implements FeedRepository {
  _StateFeed(this.mode);

  final _Feed mode;

  Future<List<FeedItem>> _answer() => switch (mode) {
    _Feed.loading => Completer<List<FeedItem>>().future,
    _Feed.error => Future<List<FeedItem>>.error(StateError('offline')),
    _ => Future<List<FeedItem>>.value(<FeedItem>[]),
  };

  @override
  Future<List<FeedItem>> following({int page = 0}) => _answer();

  @override
  Future<List<FeedItem>> forYou({int page = 0}) => _answer();
}

class _StateExplore extends PostRepositoryFake {
  _StateExplore(this.mode);

  final _Feed mode;

  @override
  Future<ExploreResults> explore({
    String query = '',
    String? tag,
    String? category,
    bool nearMe = false,
  }) => switch (mode) {
    _Feed.loading => Completer<ExploreResults>().future,
    _Feed.error => Future<ExploreResults>.error(StateError('offline')),
    _Feed.empty => Future<ExploreResults>.value(
      const ExploreResults(posts: <Post>[]),
    ),
    _Feed.loaded => super.explore(
      query: query,
      tag: tag,
      category: category,
      nearMe: nearMe,
    ),
  };
}

class _Page {
  const _Page(
    this.name,
    this.path, {
    this.feed = _Feed.loaded,
    this.explore = _Feed.loaded,
    this.overrides = const <Override>[],
    this.tryOn,
    this.before,
    this.state = false,
    this.list = false,
    this.designer = false,
    this.stream = false,
  });

  /// The Home post feed (C121): one column, so a side may be blank by what
  /// the column leaves of the region and the empty-block rule does not apply.
  final bool stream;

  final String name;
  final String path;
  final _Feed feed;
  final _Feed explore;
  final List<Override> overrides;

  /// A Try On repository in place of the dev fake.
  final TryOnRepository? tryOn;
  final Future<void> Function(WidgetTester tester)? before;

  /// A Loading, Empty, Error or No Access state: checked by
  /// [_expectCentredState] instead of the band rule.
  final bool state;

  /// A list of results, as long as what was found (search): the band rule
  /// applies, the empty-block rule does not.
  final bool list;

  /// The viewer is a designer (Create Menu shows Look and Reel).
  final bool designer;
}

const String _post = 'post-iyabo-agbada-royal';

SafetyRepositoryFake _safety() =>
    SafetyRepositoryFake()
      ..reviewItems['rv-1'] = ReviewItem(
        id: 'rv-1',
        title: 'Ivory mermaid gown, first fitting',
        postedAt: DateTime(2026, 12, 7, 9),
        imageUrl: '/social/looks/adaora-ivory-mermaid.jpg',
      );

BuildContext _shell(WidgetTester tester) =>
    tester.element(find.byType(AppShell));

Future<void> Function(WidgetTester) _tap(Finder finder) => (tester) async {
  await tester.tap(finder.first);
  await tester.pumpAndSettle();
};

/// The 3D viewer's web view, which a widget test cannot run.
Widget _stageStandIn(BuildContext context, TryOnStageSurfaceSpec spec) =>
    const Placeholder();

Future<void> _tryOn(WidgetTester tester) async {
  unawaited(
    Navigator.of(_shell(tester)).push<void>(
      PageRouteBuilder<void>(
        pageBuilder: (_, _, _) => const TryOnScreen(postId: _post),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

final List<_Page> _pages = <_Page>[
  const _Page('home', '/', stream: true),
  _Page(
    'home for you',
    '/',
    before: _tap(find.text('For You')),
    stream: true,
  ),
  const _Page('discover', '/discover'),
  _Page('discover men', '/discover', before: _tap(find.text('Men'))),
  _Page(
    'explore results',
    '/discover',
    list: true,
    before: (tester) async {
      await tester.enterText(find.byType(EditableText).first, 'ankara');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();
    },
  ),
  const _Page('post detail', '/post/$_post'),
  const _Page('post comments', '/post/$_post/comments'),
  const _Page('under review', '/under-review/rv-1'),
  _Page(
    'try on',
    '/',
    overrides: <Override>[
      bodyRepositoryProvider.overrideWithValue(const BodyRepositoryFake()),
      tryOnStageSurfaceProvider.overrideWithValue(_stageStandIn),
    ],
    before: _tryOn,
  ),
  const _Page('home empty', '/', feed: _Feed.empty, state: true),
  const _Page('discover empty', '/discover', explore: _Feed.empty, state: true),
  const _Page('discover error', '/discover', explore: _Feed.error, state: true),
  const _Page('home error', '/', feed: _Feed.error, state: true),
  const _Page(
    'under review no access',
    '/under-review/$_post',
    state: true,
  ),
  // The sample vault's scans now build a body (C24 gave them hips): no
  // body is a viewer without one.
  _Page(
    'try on no body',
    '/',
    tryOn: TryOnRepositoryFake()..noPerson = true,
    overrides: <Override>[
      bodyRepositoryProvider.overrideWithValue(
        const BodyRepositoryFake(body: null),
      ),
    ],
    before: _tryOn,
    state: true,
  ),
];

/// Home and Discover while they load: the grids of loading cards and tiles
/// across the page.
const List<_Page> _loading = <_Page>[
  _Page('home loading', '/', feed: _Feed.loading, stream: true),
  _Page('discover loading', '/discover', explore: _Feed.loading),
];

Future<void> _open(
  WidgetTester tester,
  _Page page,
  Size size, {
  double textScale = 1,
  bool runBefore = true,
}) async {
  useWindow(tester, size, textScale: textScale);
  await pumpBootedApp(
    tester,
    reducedMotion: true,
    settle: false,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    feedRepository: page.feed == _Feed.loaded ? null : _StateFeed(page.feed),
    postRepository: page.explore == _Feed.loaded
        ? null
        : _StateExplore(page.explore),
    safetyRepository: _safety(),
    earningsRepository: page.designer
        ? EarningsRepositoryFake(viewer: 'maisonadaora')
        : null,
    tryOnRepository: page.tryOn,
    overrides: page.overrides,
  );
  final loading = page.feed == _Feed.loading || page.explore == _Feed.loading;
  Future<void> settle() async {
    if (!loading) {
      await tester.pumpAndSettle();
      return;
    }
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  await settle();
  if (page.path != '/') {
    routerOf(tester).go(page.path);
    await settle();
  }
  if (runBefore) await page.before?.call(tester);
  expect(
    routerOf(tester).routerDelegate.state.uri.path,
    page.path,
    reason: '${page.name} opened somewhere else',
  );
}

/// The state's page spans the region beside the rail (from the rail's right
/// edge to the window's) and the state stands centred in it.
void _expectCentredState(WidgetTester tester, String name) {
  final window = tester.view.physicalSize / tester.view.devicePixelRatio;
  // An Empty State draws its message through a StateMessage.
  final state = find.byType(StateMessage);
  expect(state, findsOneWidget, reason: '$name shows no state');
  var start = 0.0;
  final rails = find.byType(AppSideRail);
  if (rails.evaluate().isNotEmpty) {
    final box = tester.renderObject<RenderBox>(rails.first);
    start = box.localToGlobal(Offset.zero).dx + box.size.width;
  }
  final page = tester.getRect(
    find.ancestor(of: state, matching: find.byType(Scaffold)).first,
  );
  expect(
    page.left,
    lessThanOrEqualTo(start + 2),
    reason: '$name: the page starts at ${page.left}, after the rail at $start',
  );
  expect(
    page.right,
    greaterThanOrEqualTo(window.width - 2),
    reason: '$name: the page ends at ${page.right} of ${window.width}',
  );
  final centre = tester.getRect(state).center.dx;
  var regionCentre = (start + window.width) / 2;
  // Home's side column (R26, panes where they help) stands beside the feed
  // from 1024: the state is centred in the feed's pane, the pair centred in
  // the region.
  if (find.byType(HomeSideColumn).evaluate().isNotEmpty) {
    regionCentre -=
        (FeedPageLayout.sideWidth + FeedPageLayout.sideGap(window.width)) / 2;
  }
  expect(
    (centre - regionCentre).abs(),
    lessThanOrEqualTo(2),
    reason:
        '$name: the state is centred at $centre, not in the region '
        '(centre $regionCentre)',
  );
}

/// A sheet opened over a page: [open] shows it once [page] is up.
class _SheetCase {
  const _SheetCase(
    this.name,
    this.page,
    this.open, {
    this.clear = false,
    this.reveal,
  });

  final String name;
  final _Page page;
  final Future<void> Function(WidgetTester tester) open;

  /// The scrim is clear (the Create Menu card): nothing dims.
  final bool clear;

  /// The control [open] taps, scrolled into view before the page is read: a
  /// post at the web card width stands taller than a landscape window.
  final Finder Function()? reveal;

  /// The narrowest a card is (the Create Menu's).
  static const double minWidth = 320;
}

Future<void> Function(WidgetTester) _show(
  Future<Object?> Function(BuildContext shell) open,
) => (tester) async {
  unawaited(open(_shell(tester)));
  await tester.pumpAndSettle();
};

const ServedAd _ad = ServedAd(
  serveId: 'srv-1',
  advertiser: 'Maison Adaora',
  advertiserUsername: 'maisonadaora',
  kind: 'promoted_post',
  postId: 'post-adaora-ivory-mermaid',
  cta: 'view_look',
);

const _Page _home = _Page('home', '/', stream: true);

Finder _shareAction() => find.byWidgetPredicate(
  (w) => w is MediaAction && w.kind == MediaActionKind.share,
);

final List<_SheetCase> _sheets = <_SheetCase>[
  _SheetCase('share look', _home, _tap(_shareAction()), reveal: _shareAction),
  _SheetCase('create chooser', _home, _show(showCreateChooser)),
  _SheetCase(
    'create menu (buyer)',
    _home,
    _show(showCreateMenu),
    clear: true,
  ),
  _SheetCase(
    'create menu (designer)',
    const _Page('home', '/', designer: true, stream: true),
    (tester) async {
      await _show(showCreateMenu)(tester);
      expect(find.text('Look'), findsOneWidget);
      expect(find.text('Reel'), findsOneWidget);
    },
    clear: true,
  ),
  _SheetCase(
    'post options',
    _home,
    _show(
      (shell) => showPostOptionsSheet(
        shell,
        postId: _post,
        authorUsername: 'iyabo.asooke',
        authorName: 'Iyabo Asooke',
        onRequest: () {},
      ),
    ),
  ),
  _SheetCase(
    'repost',
    _home,
    _show((shell) => showRepostSheet(shell, subjectId: _post)),
  ),
  _SheetCase(
    'look sheet',
    _home,
    (tester) async {
      await _show((shell) => showLookSheet(shell, postId: _post))(tester);
      expect(find.text('Message Designer'), findsOneWidget);
    },
  ),
  _SheetCase(
    'look sheet (try on)',
    _home,
    _show((shell) => showLookSheet(shell, postId: _post, tryOn: true)),
  ),
  _SheetCase(
    'report',
    _home,
    _show(
      (shell) => showReportSheet(
        shell,
        const ReportSubject(ReportSubjectKind.post, _post),
        blockUsername: 'iyabo.asooke',
        blockName: 'Iyabo Asooke',
      ),
    ),
  ),
  _SheetCase(
    'block',
    _home,
    _show(
      (shell) => showBlockSheet(
        shell,
        'iyabo.asooke',
        displayName: 'Iyabo Asooke',
        location: 'Lagos',
      ),
    ),
  ),
  _SheetCase(
    'ad menu',
    _home,
    _show((shell) => showAdMenu(shell, serveId: 'srv-1', ad: _ad)),
  ),
  _SheetCase(
    'ad why',
    _home,
    _show((shell) => showAdWhy(shell, serveId: 'srv-1', ad: _ad)),
  ),
  _SheetCase(
    'filters',
    const _Page('discover', '/discover'),
    _show(
      (shell) => showExploreFilterSheet(
        shell,
        current: const ExploreFilters(),
        cities: const <String>['Accra', 'Lagos', 'London'],
        rates: null,
        viewerCurrency: null,
      ),
    ),
  ),
  _SheetCase(
    'comments over a post',
    const _Page('post detail', '/post/$_post'),
    _tap(find.textContaining('View all')),
  ),
  _SheetCase(
    'comments page (deep link)',
    const _Page('post detail', '/post/$_post'),
    (tester) async {
      routerOf(tester).go('/post/$_post/comments');
      await tester.pumpAndSettle();
    },
  ),
];

/// The window's pixels, RGBA.
Future<({Uint8List rgba, int width, int height})> _grab(
  WidgetTester tester,
) async {
  late Uint8List rgba;
  late int width;
  late int height;
  await tester.runAsync(() async {
    final view = tester.binding.renderViews.first;
    final layer = view.debugLayer! as OffsetLayer;
    final image = await layer.toImage(Offset.zero & view.size);
    width = image.width;
    height = image.height;
    rgba = (await image.toByteData())!.buffer.asUint8List();
    image.dispose();
  });
  return (rgba: rgba, width: width, height: height);
}

/// Where the region beside the rail starts (0 with no rail).
double _railEnd(WidgetTester tester) {
  final rails = find.byType(AppSideRail);
  if (rails.evaluate().isEmpty) return 0;
  final box = tester.renderObject<RenderBox>(rails.first);
  return box.localToGlobal(Offset.zero).dx + box.size.width;
}

int _rgb(Color c) =>
    ((c.r * 255).round() << 16) |
    ((c.g * 255).round() << 8) |
    (c.b * 255).round();

/// The grid cell of the empty-block rule.
const int _cell = 8;

/// Fails when the page leaves an empty block (only the page's ground, no
/// content) larger than an eighth of the region beside the rail, at least a
/// fifth of the window wide and 15% of it high: the copy in a narrow column
/// with a blank strip beside it, a page whose lower third is empty, a pane
/// with nothing between its rows and its button (C84).
Future<void> _expectNoBlankBlock(WidgetTester tester, _Page page) async {
  final colors = Theme.of(
    tester.element(find.byType(Scaffold).first),
  ).extension<AppColors>()!;
  final grounds = <int>{
    _rgb(colors.bgSurface),
    _rgb(colors.bgGround),
    _rgb(colors.bgImmersive),
  }.toList();
  final start = _railEnd(tester).ceil();
  final shot = await _grab(tester);
  bool ground(int x, int y) {
    final i = (y * shot.width + x) * 4;
    for (final g in grounds) {
      if ((shot.rgba[i] - ((g >> 16) & 0xFF)).abs() <= 2 &&
          (shot.rgba[i + 1] - ((g >> 8) & 0xFF)).abs() <= 2 &&
          (shot.rgba[i + 2] - (g & 0xFF)).abs() <= 2) {
        return true;
      }
    }
    return false;
  }

  final cols = (shot.width - start) ~/ _cell;
  final rows = shot.height ~/ _cell;
  // A cell is blank when every other pixel in it is ground.
  final blank = List<List<bool>>.generate(rows, (r) {
    return List<bool>.generate(cols, (c) {
      for (var dy = 0; dy < _cell; dy += 2) {
        for (var dx = 0; dx < _cell; dx += 2) {
          if (!ground(start + c * _cell + dx, r * _cell + dy)) return false;
        }
      }
      return true;
    });
  });
  final lastRow = rows - 1;
  // The largest all-blank rectangle, by the histogram of blank cells above
  // each cell.
  final heights = List<int>.filled(cols, 0);
  var best = (area: 0, w: 0, h: 0, x: 0, y: 0);
  for (var r = 0; r <= lastRow; r++) {
    for (var c = 0; c < cols; c++) {
      heights[c] = blank[r][c] ? heights[c] + 1 : 0;
    }
    final stack = <int>[];
    for (var c = 0; c <= cols; c++) {
      final h = c == cols ? 0 : heights[c];
      while (stack.isNotEmpty && heights[stack.last] >= h) {
        final top = stack.removeLast();
        final left = stack.isEmpty ? 0 : stack.last + 1;
        final w = c - left;
        final area = w * heights[top];
        if (area > best.area) {
          best = (area: area, w: w, h: heights[top], x: left, y: r);
        }
      }
      stack.add(c);
    }
  }
  final window = Size(shot.width.toDouble(), shot.height.toDouble());
  final blockW = best.w * _cell;
  final blockH = best.h * _cell;
  final share = best.area / (cols * rows);
  final large =
      share > 0.125 &&
      blockW >= window.width * 0.2 &&
      blockH >= window.height * 0.15;
  expect(
    large,
    isFalse,
    reason:
        '${page.name}: an empty block $blockW x $blockH at x '
        '${start + best.x * _cell}, ending at y ${(best.y + 1) * _cell} '
        '(${(share * 100).toStringAsFixed(1)}% of the page)',
  );
}

double _luma(Uint8List rgba, int i) =>
    0.2126 * rgba[i] + 0.7152 * rgba[i + 1] + 0.0722 * rgba[i + 2];

/// The open sheet: its scrim dims the rail and every edge of the window
/// (unless [_SheetCase.clear]), and its card is centred on the whole window,
/// inside it, at least [_SheetCase.minWidth] wide. The card is found as the
/// pixels that are not the page under it, dimmed.
void _expectSheet(
  _SheetCase sheet,
  ({Uint8List rgba, int width, int height}) before,
  ({Uint8List rgba, int width, int height}) after,
  double railEnd,
) {
  final w = after.width;
  final h = after.height;
  const keep = 1 - 0x5C / 255;
  bool dimmed(int i) {
    for (var k = 0; k < 3; k++) {
      final want = before.rgba[i + k] * keep;
      if ((after.rgba[i + k] - want).abs() > 3) return false;
    }
    return true;
  }

  bool changed(int i) {
    for (var k = 0; k < 3; k++) {
      if ((after.rgba[i + k] - before.rgba[i + k]).abs() > 3) return true;
    }
    return false;
  }

  if (!sheet.clear) {
    // Every edge of the window and the rail's column dim with the page.
    final probes = <({int x, int y})>[
      for (var y = 4; y < h - 4; y += 16) (x: 2, y: y),
      for (var y = 4; y < h - 4; y += 16) (x: w - 3, y: y),
      for (var x = 4; x < w - 4; x += 16) (x: x, y: 2),
      for (var x = 4; x < w - 4; x += 16) (x: x, y: h - 3),
      if (railEnd > 0)
        for (var y = 4; y < h - 4; y += 8) (x: (railEnd / 2).round(), y: y),
    ];
    var bright = 0;
    var where = '';
    for (final p in probes) {
      final i = (p.y * w + p.x) * 4;
      if (_luma(before.rgba, i) < 12) continue;
      if (!dimmed(i)) {
        bright++;
        if (where.isEmpty) where = '(${p.x}, ${p.y})';
      }
    }
    expect(
      bright,
      lessThanOrEqualTo(probes.length ~/ 50),
      reason:
          '${sheet.name}: $bright of ${probes.length} edge and rail pixels '
          'are not dimmed, the first at $where',
    );
  }
  // The card's columns and rows: those with a run of card pixels, so a
  // stray line or a caret does not widen it.
  final colCount = List<int>.filled(w, 0);
  final rowCount = List<int>.filled(h, 0);
  for (var y = 0; y < h; y += 2) {
    for (var x = 0; x < w; x += 2) {
      final i = (y * w + x) * 4;
      final card = sheet.clear ? changed(i) : !dimmed(i);
      if (!card) continue;
      colCount[x]++;
      rowCount[y]++;
    }
  }
  const run = 12;
  // The card is found right of the rail: the rail's own column (its labels'
  // soft edges) is held to the probes above.
  var left = (railEnd.ceil() + 3) ~/ 2 * 2;
  while (left < w && colCount[left] < run) {
    left += 2;
  }
  var right = (w - 1) ~/ 2 * 2;
  while (right > left && colCount[right] < run) {
    right -= 2;
  }
  var top = 0;
  while (top < h && rowCount[top] < run) {
    top += 2;
  }
  var bottom = (h - 1) ~/ 2 * 2;
  while (bottom > top && rowCount[bottom] < run) {
    bottom -= 2;
  }
  expect(right, greaterThan(left), reason: '${sheet.name}: no card found');
  expect(bottom, greaterThan(top), reason: '${sheet.name}: no card found');
  final cardW = right - left + 2;
  final gapL = left;
  final gapR = w - right - 2;
  expect(
    (gapL - gapR).abs(),
    lessThanOrEqualTo(6),
    reason:
        '${sheet.name}: the card spans x $left to $right, not centred on the '
        '$w px window',
  );
  expect(
    cardW,
    greaterThanOrEqualTo(_SheetCase.minWidth),
    reason: '${sheet.name}: the card is $cardW px wide',
  );
  expect(
    top >= 8 && bottom <= h - 8 && gapL >= 8,
    isTrue,
    reason:
        '${sheet.name}: the card ($left, $top)-($right, $bottom) meets '
        'the window edge',
  );
}

void main() {
  for (final size in _sizes) {
    group(size.name, () {
      for (final page in _pages) {
        testWidgets('${page.name} fills the window', (tester) async {
          await _open(tester, page, size.size);
          expect(tester.takeException(), isNull);
          if (page.state) {
            _expectCentredState(tester, page.name);
          } else {
            await expectWholeScreen(
              tester,
              reason: page.name,
              stream: page.stream,
            );
            if (!page.list && !page.stream) {
              await _expectNoBlankBlock(tester, page);
            }
          }
        });

        testWidgets('${page.name} lays out at 2x text', (tester) async {
          await _open(tester, page, size.size, textScale: 2);
          expect(tester.takeException(), isNull);
        });
      }

      testWidgets('Discover with Men on lists men looks, no women looks', (
        tester,
      ) async {
        final men = <String>{
          for (final post in (await PostRepositoryFake().explore(
            category: 'men',
          )).posts)
            post.media.first.altText,
        };
        final all = <String>{
          for (final post in (await PostRepositoryFake().explore()).posts)
            post.media.first.altText,
        };
        final women = all.difference(men);
        expect(men, isNotEmpty);
        expect(women, isNotEmpty);

        await _open(
          tester,
          _pages.firstWhere((p) => p.name == 'discover men'),
          size.size,
        );
        final shown = <String>{
          for (final tile in tester.widgetList<ReelGridTile>(
            find.byType(ReelGridTile),
          ))
            tile.semanticLabel,
        };
        expect(shown, isNotEmpty, reason: 'no look is listed');
        expect(
          shown.difference(men),
          isEmpty,
          reason: 'a look that is not for men is listed',
        );
        expect(shown.intersection(women), isEmpty);
      });

      if (size.size.width > size.size.height) {
        testWidgets('try on in landscape: the header across the page and the '
            'fit rows at their own height', (tester) async {
          await _open(
            tester,
            _pages.firstWhere((p) => p.name == 'try on'),
            size.size,
          );
          await tester.tap(find.text('3D'));
          await tester.pumpAndSettle();
          final stage = tester.getRect(find.byType(TryOnBodyStage));
          final header = tester.getRect(find.byType(AppHeader).last);
          expect(
            header.left,
            lessThanOrEqualTo(stage.left),
            reason: 'the header sits over the pane only',
          );
          expect(header.bottom, lessThanOrEqualTo(stage.top));
          expect(find.text('Your Fit'), findsOneWidget);
          final rows = <double>[
            for (final label in <String>['Bust', 'Chest', 'Waist', 'Hips'])
              for (final element in find.text(label).evaluate())
                tester.getRect(find.byWidget(element.widget)).top,
          ]..sort();
          expect(rows.length, greaterThan(1));
          for (var i = 1; i < rows.length; i++) {
            expect(
              rows[i] - rows[i - 1],
              lessThan(100),
              reason: 'a fit row is stretched to the pane',
            );
          }
        });
      }

      for (final page in _loading) {
        testWidgets('${page.name} fills the window', (tester) async {
          await _open(tester, page, size.size);
          expect(tester.takeException(), isNull);
          await expectWholeScreen(
            tester,
            reason: page.name,
            stream: page.stream,
          );
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }

      for (final sheet in _sheets) {
        testWidgets('${sheet.name} opens as a centred card', (tester) async {
          await _open(tester, sheet.page, size.size, runBefore: false);
          final railEnd = _railEnd(tester);
          if (sheet.reveal?.call() case final control?) {
            await tester.ensureVisible(control.first);
            await tester.pumpAndSettle();
          }
          await expectWholeScreen(
            tester,
            reason: '${sheet.name}: the page',
            stream: sheet.page.stream,
          );
          // The page's pictures decode first: a deep link rebuilds the page
          // under the sheet with them drawn, so the shot to compare with must
          // have them too.
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 300)),
          );
          await tester.pumpAndSettle();
          final before = await _grab(tester);
          await sheet.open(tester);
          expect(tester.takeException(), isNull);
          final after = await _grab(tester);
          _expectSheet(sheet, before, after, railEnd);
        });
      }
    });
  }
}
