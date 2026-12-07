import 'dart:async';

import 'package:apparule/src/core/ui/app_shell.dart';
import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/media_action.dart';
import 'package:apparule/src/core/ui/side_rail.dart';
import 'package:apparule/src/core/ui/state_message.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/feed/data/feed_repository.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/explore_results.dart';
import 'package:apparule/src/features/feed/domain/feed_item.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/measurements/presentation/create_chooser.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/tryon/presentation/try_on_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show Scaffold;
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/boot_app.dart';
import 'adaptive_helpers.dart';
import 'whole_screen.dart';

/// The C84 lock for the feed and discovery family: Home, Discover, a post
/// with its comments, Under Review, Try On and the sheets over Home fill the
/// iPad window in portrait and landscape (the band rule of
/// [expectWholeScreen]); their Loading, Empty, Error and No Access states sit
/// on a page that spans the region beside the rail, centred in it, never in
/// a phone column ([_expectCentredState]).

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
    bool nearMe = false,
  }) => switch (mode) {
    _Feed.loading => Completer<ExploreResults>().future,
    _Feed.error => Future<ExploreResults>.error(StateError('offline')),
    _Feed.empty => Future<ExploreResults>.value(
      const ExploreResults(posts: <Post>[]),
    ),
    _Feed.loaded => super.explore(query: query, tag: tag, nearMe: nearMe),
  };
}

class _Page {
  const _Page(
    this.name,
    this.path, {
    this.feed = _Feed.loaded,
    this.explore = _Feed.loaded,
    this.overrides = const <Override>[],
    this.before,
    this.state = false,
  });

  final String name;
  final String path;
  final _Feed feed;
  final _Feed explore;
  final List<Override> overrides;
  final Future<void> Function(WidgetTester tester)? before;

  /// A Loading, Empty, Error or No Access state: checked by
  /// [_expectCentredState] instead of the band rule.
  final bool state;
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
  const _Page('home', '/'),
  _Page('home for you', '/', before: _tap(find.text('For You'))),
  const _Page('discover', '/discover'),
  const _Page('post detail', '/post/$_post'),
  const _Page('post comments', '/post/$_post/comments'),
  const _Page('under review', '/under-review/rv-1'),
  _Page(
    'try on',
    '/',
    overrides: <Override>[
      bodyRepositoryProvider.overrideWithValue(const BodyRepositoryFake()),
    ],
    before: _tryOn,
  ),
  _Page(
    'share sheet over home',
    '/',
    before: _tap(
      find.byWidgetPredicate(
        (w) => w is MediaAction && w.kind == MediaActionKind.share,
      ),
    ),
  ),
  _Page(
    'create sheet over home',
    '/',
    before: (tester) async {
      unawaited(showCreateChooser(_shell(tester)));
      await tester.pumpAndSettle();
    },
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
  const _Page('try on no body', '/', before: _tryOn, state: true),
];

/// Home and Discover while they load: the grids of loading cards and tiles
/// across the page.
const List<_Page> _loading = <_Page>[
  _Page('home loading', '/', feed: _Feed.loading),
  _Page('discover loading', '/discover', explore: _Feed.loading),
];

Future<void> _open(
  WidgetTester tester,
  _Page page,
  Size size, {
  double textScale = 1,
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
  await page.before?.call(tester);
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
  final state = find.byWidgetPredicate(
    (w) => w is StateMessage || w is EmptyState,
  );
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
  final regionCentre = (start + window.width) / 2;
  expect(
    (centre - regionCentre).abs(),
    lessThanOrEqualTo(2),
    reason:
        '$name: the state is centred at $centre, not in the region '
        '(centre $regionCentre)',
  );
}

void main() {
  for (final size in wholeScreenSizes) {
    group(size.name, () {
      for (final page in _pages) {
        testWidgets('${page.name} fills the window', (tester) async {
          await _open(tester, page, size.size);
          expect(tester.takeException(), isNull);
          if (page.state) {
            _expectCentredState(tester, page.name);
          } else {
            await expectWholeScreen(tester, reason: page.name);
          }
        });

        testWidgets('${page.name} lays out at 2x text', (tester) async {
          await _open(tester, page, size.size, textScale: 2);
          expect(tester.takeException(), isNull);
        });
      }

      for (final page in _loading) {
        testWidgets('${page.name} fills the window', (tester) async {
          await _open(tester, page, size.size);
          expect(tester.takeException(), isNull);
          await expectWholeScreen(tester, reason: page.name);
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }
    });
  }
}
