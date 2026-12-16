import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/models/data/models_repository.dart';
import 'package:apparule/src/features/models/data/models_repository_fake.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/top_bar_action.dart';

/// The Tag Models step of the post composer: pick models, publish, and the
/// tags are saved on the new post (PUT /posts/{id}/model-tags).
class _Recording extends ModelsRepositoryFake {
  final List<(String, List<String>)> saved = <(String, List<String>)>[];
  bool refuse = false;

  @override
  Future<List<ModelRef>> setPostModelTags(
    String postId,
    List<String> usernames,
  ) {
    saved.add((postId, usernames));
    if (refuse) throw const ModelTagError('no');
    return super.setPostModelTags(postId, usernames);
  }
}

void main() {
  Future<void> boot(WidgetTester tester, ModelsRepository models) async {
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
      modelsRepository: models,
    );
    routerOf(tester).go(const ComposerRoute().location);
    await tester.pumpAndSettle();
  }

  Future<void> tagInes(WidgetTester tester) async {
    await tester.tap(find.text('Add Photos'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Gown');
    await tester.pump();
    await tester.ensureVisible(find.text('Add Models'));
    await tester.tap(find.text('Add Models'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'ines');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add').last);
    await tester.pump();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
  }

  testWidgets('tagged models are saved on the post that was published', (
    tester,
  ) async {
    final models = _Recording();
    await boot(tester, models);

    expect(find.text('Tag Models'), findsOneWidget);
    await tagInes(tester);
    await tester.tap(topBarAction('Post'));
    // A busy Post runs no animation, so move the clock past the 900 ms upload.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(models.saved, hasLength(1));
    expect(models.saved.single.$1, startsWith('post-local-'));
    expect(models.saved.single.$2, <String>['ines.benali']);
  });

  testWidgets('a post with no tags saves none', (tester) async {
    final models = _Recording();
    await boot(tester, models);

    await tester.tap(find.text('Add Photos'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Gown');
    await tester.pump();
    await tester.tap(topBarAction('Post'));
    // A busy Post runs no animation, so move the clock past the 900 ms upload.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(models.saved, isEmpty);
  });

  testWidgets('a refused tag save says so and the post stays published', (
    tester,
  ) async {
    final models = _Recording()..refuse = true;
    await boot(tester, models);

    await tagInes(tester);
    await tester.tap(topBarAction('Post'));
    // A busy Post runs no animation, so move the clock past the 900 ms upload.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(
      find.text('The look is posted, but the model tags did not save.'),
      findsOneWidget,
    );
  });
}
