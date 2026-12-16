import 'dart:async';

import 'package:apparule/src/core/ui/chip.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/domain/tag_suggestion.dart';
import 'package:apparule/src/features/feed/presentation/composer_view_model.dart';
import 'package:apparule/src/features/feed/presentation/home_screen.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/top_bar_action.dart';

/// R120: the composer's Category and Tags. The fake picker serves an
/// agbada, a lace and a kaftan look, which the fake model reads as Men with
/// the tags Agbada, Kaftan, Lace and Linen.
class _Posts extends PostRepositoryFake {
  _Posts({this.fails = false, this.gate}) : super(uploadDelay: Duration.zero);

  /// The suggestion call throws.
  final bool fails;

  /// The suggestion call waits for this.
  final Completer<void>? gate;

  /// Each suggestion call waits for the next of these, in call order.
  final List<Completer<void>> gates = <Completer<void>>[];

  int suggestCalls = 0;
  List<String>? published;

  @override
  Future<TagSuggestion> suggestTags({
    required List<PostMedia> media,
    required String caption,
  }) async {
    suggestCalls++;
    if (fails) throw StateError('model unavailable');
    final own = gates.isEmpty ? null : gates.removeAt(0);
    await own?.future;
    await gate?.future;
    return super.suggestTags(media: media, caption: caption);
  }

  @override
  Future<Post> createPost({
    required String caption,
    required List<PostMedia> media,
    String? snapshotSessionId,
    List<String> styleTags = const <String>[],
    double? garmentLengthCm,
  }) {
    published = styleTags;
    return super.createPost(
      caption: caption,
      media: media,
      snapshotSessionId: snapshotSessionId,
      styleTags: styleTags,
      garmentLengthCm: garmentLengthCm,
    );
  }
}

void main() {
  const caption = 'Agbada set — brocade, relaxed fit.';

  Future<void> bootToComposer(WidgetTester tester, _Posts posts) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      earningsRepository: EarningsRepositoryFake(
        viewer: 'maisonadaora',
        resolveDelay: Duration.zero,
      ),
      postRepository: posts,
    );
    routerOf(tester).go(const ComposerRoute().location);
    await tester.pumpAndSettle();
  }

  Future<void> addPhotos(WidgetTester tester) async {
    await tester.tap(find.text('Add Photos'));
    await tester.pumpAndSettle();
  }

  Future<void> typeCaption(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField).first, caption);
    await tester.pump();
  }

  bool lit(WidgetTester tester, String label) => tester
      .widget<AppChip>(find.widgetWithText(AppChip, label).first)
      .selected;

  Future<void> tapChip(WidgetTester tester, String label) async {
    await tester.ensureVisible(find.widgetWithText(AppChip, label).first);
    await tester.tap(find.widgetWithText(AppChip, label).first);
    await tester.pumpAndSettle();
  }

  testWidgets('the photos fill in the audience and tags as chips the poster '
      'can edit', (tester) async {
    await bootToComposer(tester, _Posts());
    expect(find.text('Category and Tags'), findsNothing);

    await addPhotos(tester);

    expect(find.text('Category and Tags'), findsOneWidget);
    expect(lit(tester, 'Men'), isTrue);
    expect(lit(tester, 'Women'), isFalse);
    expect(lit(tester, 'Unisex'), isFalse);
    for (final tag in <String>['Agbada', 'Kaftan', 'Lace', 'Linen']) {
      expect(lit(tester, tag), isTrue, reason: tag);
    }
  });

  testWidgets('a tag is removed with a tap, one is added from the '
      'vocabulary and the audience is changed', (tester) async {
    await bootToComposer(tester, _Posts());
    await addPhotos(tester);

    await tapChip(tester, 'Lace');
    expect(find.widgetWithText(AppChip, 'Lace'), findsNothing);

    await tapChip(tester, 'Add Tag');
    expect(find.text('Add Tags'), findsOneWidget);
    expect(find.text('Garment'), findsOneWidget);
    expect(find.text('Occasion'), findsOneWidget);
    expect(find.text('Fabric'), findsOneWidget);
    await tapChip(tester, 'Silk');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Add Tags'), findsNothing);
    expect(lit(tester, 'Silk'), isTrue);

    await tapChip(tester, 'Women');
    expect(lit(tester, 'Women'), isTrue);
    expect(lit(tester, 'Men'), isFalse);
    // The lit one again clears it: the server tags the post afterwards.
    await tapChip(tester, 'Women');
    expect(lit(tester, 'Women'), isFalse);
  });

  testWidgets('publish sends the audience first, then the chosen tags', (
    tester,
  ) async {
    final posts = _Posts();
    await bootToComposer(tester, posts);
    await addPhotos(tester);
    await typeCaption(tester);
    await tapChip(tester, 'Women');
    await tapChip(tester, 'Lace');
    await tapChip(tester, 'Add Tag');
    await tapChip(tester, 'Silk');
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    await tester.tap(topBarAction('Post'));
    await tester.pumpAndSettle();

    expect(posts.published, <String>[
      'women',
      'agbada',
      'kaftan',
      'linen',
      'silk',
    ]);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('a failed suggestion leaves the audience and the vocabulary '
      'to fill by hand, with no error, and the post still goes out', (
    tester,
  ) async {
    final posts = _Posts(fails: true);
    await bootToComposer(tester, posts);
    await addPhotos(tester);
    await typeCaption(tester);

    expect(find.text('Category and Tags'), findsOneWidget);
    expect(find.text('Something went wrong — try again.'), findsNothing);
    for (final audience in <String>['Women', 'Men', 'Unisex']) {
      expect(lit(tester, audience), isFalse);
    }
    expect(find.widgetWithText(AppChip, 'Add Tag'), findsOneWidget);
    expect(find.byType(Skeleton), findsNothing);
    expect(topBarActionEnabled(tester, 'Post'), isTrue);

    await tapChip(tester, 'Unisex');
    await tester.tap(topBarAction('Post'));
    await tester.pumpAndSettle();

    expect(posts.published, <String>['unisex']);
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('while the suggestion runs the rows show as placeholders and '
      'Post is not held back', (tester) async {
    final gate = Completer<void>();
    final posts = _Posts(gate: gate);
    await bootToComposer(tester, posts);
    await addPhotos(tester);
    await typeCaption(tester);

    expect(find.byType(Skeleton), findsNWidgets(7));
    expect(find.widgetWithText(AppChip, 'Women'), findsNothing);
    expect(find.widgetWithText(AppChip, 'Add Tag'), findsNothing);
    expect(topBarActionEnabled(tester, 'Post'), isTrue);

    gate.complete();
    await tester.pumpAndSettle();

    expect(find.byType(Skeleton), findsNothing);
    expect(lit(tester, 'Men'), isTrue);
  });

  testWidgets('the suggestion is read once per change of photos, never per '
      'key of the caption', (tester) async {
    final posts = _Posts();
    await bootToComposer(tester, posts);
    await addPhotos(tester);
    expect(posts.suggestCalls, 1);

    await typeCaption(tester);
    await tester.enterText(find.byType(TextField).first, '$caption More words');
    await tester.pump();
    expect(posts.suggestCalls, 1);

    await tester.tap(find.bySemanticsLabel('Remove photo 1'));
    await tester.pumpAndSettle();
    expect(posts.suggestCalls, 2);

    await tester.tap(find.bySemanticsLabel('Add Photos'));
    await tester.pumpAndSettle();
    expect(posts.suggestCalls, 3);
  });

  testWidgets("the poster's choices outlive a new suggestion", (tester) async {
    await bootToComposer(tester, _Posts());
    await addPhotos(tester);
    await tapChip(tester, 'Women');
    await tapChip(tester, 'Lace');

    await tester.tap(find.bySemanticsLabel('Remove photo 3'));
    await tester.pumpAndSettle();

    expect(lit(tester, 'Women'), isTrue);
    expect(find.widgetWithText(AppChip, 'Lace'), findsNothing);
  });

  group('ComposerTags', () {
    late ProviderContainer container;
    late _Posts posts;

    ProviderContainer make(_Posts repository) => ProviderContainer(
      overrides: [postRepositoryProvider.overrideWithValue(repository)],
    );

    PostMedia photo(String name) =>
        PostMedia(url: '/social/looks/$name.jpg', altText: '');

    tearDown(() => container.dispose());

    test("an empty set of photos clears the suggestion and the poster's "
        'choices', () async {
      posts = _Posts();
      container = make(posts);
      final tags = container.listen(composerTagsProvider, (_, _) {});
      final notifier = container.read(composerTagsProvider.notifier);
      await notifier.suggest(
        media: <PostMedia>[photo('iyabo-agbada-royal')],
        caption: '',
      );
      expect(tags.read().audience, PostAudience.men);
      notifier.setAudience(PostAudience.women);

      await notifier.suggest(media: const <PostMedia>[], caption: '');

      expect(tags.read().audience, isNull);
      expect(tags.read().tags, isEmpty);
      expect(tags.read().status, TagSuggestionStatus.idle);
      // A fresh set of photos is suggested without the old choice.
      await notifier.suggest(
        media: <PostMedia>[photo('iyabo-agbada-royal')],
        caption: '',
      );
      expect(tags.read().audience, PostAudience.men);
    });

    test('a suggestion that is overtaken by a newer one is dropped', () async {
      final older = Completer<void>();
      final newer = Completer<void>();
      posts = _Posts()..gates.addAll(<Completer<void>>[older, newer]);
      container = make(posts);
      final tags = container.listen(composerTagsProvider, (_, _) {});
      final notifier = container.read(composerTagsProvider.notifier);

      final first = notifier.suggest(
        media: <PostMedia>[photo('iyabo-agbada-royal')],
        caption: '',
      );
      final second = notifier.suggest(
        media: <PostMedia>[photo('adaora-bridal-dress')],
        caption: '',
      );
      newer.complete();
      await second;
      older.complete();
      await first;

      expect(tags.read().audience, PostAudience.women);
      expect(tags.read().tags, containsAll(<String>['dress', 'bridal']));
      expect(tags.read().tags, isNot(contains('agbada')));
    });

    test('styleTags puts the audience word first', () {
      const state = ComposerTagsState(
        audience: PostAudience.unisex,
        tags: <String>['jacket', 'denim'],
      );
      expect(state.styleTags, <String>['unisex', 'jacket', 'denim']);
      expect(
        const ComposerTagsState(tags: <String>['coat']).styleTags,
        <String>[
          'coat',
        ],
      );
    });
  });
}
