import 'dart:async';

import 'package:apparule/src/core/ui/look_tag_chip.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/features/feed/data/post_repository_api.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/reels/data/reel_repository_api.dart';
import 'package:apparule/src/features/reels/data/reel_repository_fake.dart';
import 'package:apparule/src/features/reels/presentation/reels_screen.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository.dart';
import 'package:apparule/src/features/tryon/data/try_on_repository_fake.dart';
import 'package:apparule/src/features/tryon/domain/try_on_look.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';
import '../../../../helpers/recording_dio.dart';

const String _reelId = 'f3a6a2c4-0b53-4d6c-9a52-2f6a1d0f6c11';

Map<String, Object?> _designer() => <String, Object?>{
  'id': 'designer-1',
  'username': 'atelier.ifeoma',
  'display_name': 'Awa Sarr Couture',
  'avatar_url': '/social/avatars/aicha.kone.jpg',
  'is_designer': true,
  'verified': true,
};

/// The Reel of `GET /api/v1/reels`: a post of kind reel, its price as money.
Map<String, Object?> _reelJson() => <String, Object?>{
  'id': _reelId,
  'kind': 'reel',
  'designer': _designer(),
  'caption': 'Last look',
  'price': <String, Object?>{'amount_minor': 18500000, 'currency': 'XOF'},
  'duration_ms': 5000,
  'playback': <String, Object?>{
    'state': 'ready',
    'poster_url': '/social/looks/adaora-ivory-mermaid.jpg',
  },
  'like_count': 4,
  'comment_count': 2,
  'repost_count': 1,
  'view_count': 90,
  'created_at': '2026-12-05T08:00:00Z',
};

/// The same Reel as `GET /api/v1/posts/{id}` answers it: the post shape.
Map<String, Object?> _postJson() => <String, Object?>{
  'id': _reelId,
  'designer': _designer(),
  'caption': 'Last look',
  'style_tags': <String>['agbada'],
  'base_price_cents': 18500000,
  'currency': 'XOF',
  'turnaround_days': 14,
  'media': <Object?>[
    <String, Object?>{
      'id': 'm1',
      'url': '/social/looks/adaora-ivory-mermaid.jpg',
      'alt_text': 'Look',
    },
  ],
  'like_count': 4,
  'comment_count': 2,
  'liked': false,
  'saved': false,
  'created_at': '2026-12-05T08:00:00Z',
};

/// The repositories the dev flavor wires with `API_URL` set: the Reels list
/// and the post detail both ride the engine. [postOk] decides whether
/// `GET /posts/{id}` answers.
class _Engine {
  _Engine({this.postOk = true});

  bool postOk;

  late final RecordingDio rig = RecordingDio((options, _) {
    if (options.path == '/api/v1/reels') {
      return jsonReply(200, <String, Object?>{
        'items': <Object?>[_reelJson()],
        'next_cursor': null,
      });
    }
    if (options.path == '/api/v1/posts/$_reelId') {
      return postOk
          ? jsonReply(200, _postJson())
          : jsonReply(500, <String, Object?>{'error': 'unavailable'});
    }
    return jsonReply(404, <String, Object?>{'error': 'not_found'});
  });

  ReelRepositoryApi get reels => ReelRepositoryApi(dio: rig.dio);

  PostRepositoryApi get posts =>
      PostRepositoryApi(dio: rig.dio, fallback: PostRepositoryFake());
}

/// The owner's iPhone showed the sheet as the grabber, the title "Look" and
/// an empty 160 high body (build b3605bd3). None of that may come back.
void _expectNotTheEmptyPlaceholder(WidgetTester tester) {
  final sheet = find.byType(Sheet);
  expect(
    find.descendant(of: sheet, matching: find.text('Look')),
    findsNothing,
    reason: 'the placeholder title',
  );
  expect(
    find.descendant(
      of: sheet,
      matching: find.byWidgetPredicate(
        (w) => w is SizedBox && w.height == 160 && w.child == null,
      ),
    ),
    findsNothing,
    reason: 'the empty 160 high placeholder body',
  );
  // The placeholder sheet was 302 high on the 393 x 852 phone; the look's
  // picture alone is 220 and the two buttons sit under it.
  final body = find.descendant(
    of: sheet,
    matching: find.text('Made to Measure'),
  );
  expect(body, findsWidgets, reason: 'the price block is drawn');
  expect(_cardHeight(tester), greaterThan(400));
}

/// The drawn sheet: the outer clip, as the Sheet itself fills the window.
double _cardHeight(WidgetTester tester) => tester
    .getSize(
      find
          .descendant(of: find.byType(Sheet), matching: find.byType(ClipRRect))
          .first,
    )
    .height;

/// A post repository whose look-up answers when the test says.
class _SlowPosts extends PostRepositoryFake {
  final Completer<Post> gate = Completer<Post>();

  @override
  Future<Post> post(String id) => gate.future;
}

Future<void> _frames(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// A look the designer has said nothing about yet and the server has no
/// render for: nothing to try.
class _NothingToTry extends TryOnRepositoryFake {
  @override
  Future<TryOnLook> look(String postId) async => TryOnLook(
    id: postId,
    designer: 'Awa Sarr Couture',
    city: '',
    title: 'Last look',
    fabrics: const <TryOnFabric>[],
    colours: const <TryOnColour>[],
    fitPoints: const <TryOnFitPoint>[],
    sizeLabel: '',
    sizeNote: '',
    leadDays: 14,
  );
}

Future<void> _openOnPhone(
  WidgetTester tester,
  _Engine engine, {
  TryOnRepository? tryOn,
}) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    const ReelsScreen(),
    reelRepository: engine.reels,
    postRepository: engine.posts,
    tryOnRepository: tryOn,
    reducedMotion: true,
  );
  await _frames(tester);
}

void main() {
  group(
    'Look Sheet on a phone, from the repositories the dev flavor wires',
    () {
      testWidgets('the price pill opens a sheet with Request This Look', (
        tester,
      ) async {
        final engine = _Engine();
        await _openOnPhone(tester, engine);

        expect(find.byType(LookTagChip), findsWidgets);
        await tester.tap(find.byType(LookTagChip).first);
        await _frames(tester);

        expect(find.byType(Sheet), findsOneWidget);
        expect(find.text('Request This Look'), findsOneWidget);
        expect(find.text('Try On'), findsOneWidget);
        expect(find.text('Awa Sarr Couture'), findsWidgets);
        _expectNotTheEmptyPlaceholder(tester);
        expect(
          engine.rig.requests.map((r) => r.options.path),
          contains('/api/v1/posts/$_reelId'),
        );
        expect(tester.takeException(), isNull);
      });

      testWidgets('a look with nothing to try offers no Try On; Request '
          'This Look stands alone', (tester) async {
        await _openOnPhone(tester, _Engine(), tryOn: _NothingToTry());
        await tester.tap(find.byType(LookTagChip).first);
        await _frames(tester);

        expect(find.text('Request This Look'), findsOneWidget);
        expect(find.text('Try On'), findsNothing);
        expect(tester.takeException(), isNull);
      });

      testWidgets('an unreachable post keeps Request This Look and offers '
          'Try Again, and a retry loads the look', (tester) async {
        final engine = _Engine(postOk: false);
        await _openOnPhone(tester, engine);

        await tester.tap(find.byType(LookTagChip).first);
        await _frames(tester);

        expect(find.text('Couldn’t load this look'), findsOneWidget);
        expect(find.text('Try Again'), findsOneWidget);
        expect(find.text('Request This Look'), findsOneWidget);

        engine.postOk = true;
        await tester.tap(find.text('Try Again'));
        await _frames(tester);

        expect(find.text('Couldn’t load this look'), findsNothing);
        expect(find.text('Request This Look'), findsOneWidget);
        expect(find.text('Try On'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    },
  );

  testWidgets('a phone opens the Look Sheet from the sample Reels too', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      const ReelsScreen(),
      reelRepository: ReelRepositoryFake(),
      reducedMotion: true,
    );
    await _frames(tester);

    await tester.tap(find.byType(LookTagChip).first);
    await _frames(tester);

    expect(find.text('Request This Look'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('while the look loads the sheet draws the skeleton and the '
      'title, then the look with both buttons', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final posts = _SlowPosts();
    final reels = await ReelRepositoryFake().reels();
    await tester.pumpApp(
      const ReelsScreen(),
      reelRepository: ReelRepositoryFake(),
      postRepository: posts,
      reducedMotion: true,
    );
    await _frames(tester);

    await tester.tap(find.byType(LookTagChip).first);
    await _frames(tester);

    final sheet = find.byType(Sheet);
    expect(sheet, findsOneWidget);
    expect(
      find.descendant(of: sheet, matching: find.byType(Skeleton)),
      findsWidgets,
      reason: 'a visible loading state, never an empty body',
    );
    expect(find.text('Request This Look'), findsNothing);
    expect(_cardHeight(tester), greaterThan(400));
    expect(reels.first.lookLabel, isNotNull);

    posts.gate.complete(
      await PostRepositoryFake().post(reels.first.lookPostId!),
    );
    await _frames(tester);

    expect(find.text('Request This Look'), findsOneWidget);
    expect(find.text('Try On'), findsOneWidget);
    _expectNotTheEmptyPlaceholder(tester);
    expect(tester.takeException(), isNull);
  });
}
