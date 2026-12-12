import 'package:apparule/src/core/paging/app_refresh_scroll_view.dart';
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/models/data/models_repository_fake.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';
import 'package:apparule/src/features/models/presentation/model_profile_screen.dart';
import 'package:apparule/src/features/models/presentation/models_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/paged_fakes.dart';
import '../../../../helpers/pump_app.dart';

/// A model tagged in 45 looks.
class _Tagged extends ModelsRepositoryFake {
  final PageScript script = PageScript();

  @override
  Future<PagedPage<TaggedLook>> taggedLooksPage(
    String username, {
    String? cursor,
  }) async => script.serve(<TaggedLook>[
    for (var i = 0; i < 45; i++)
      TaggedLook(id: 'post-tagged-$i', caption: 'Look $i'),
  ], cursor);
}

PagedState<TaggedLook> _state(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(ModelProfileScreen)),
).read(modelTaggedLooksProvider('ines.benali')).requireValue;

Future<void> _pump(WidgetTester tester, _Tagged models) async {
  tester.view
    ..physicalSize = const Size(393, 800)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    const ModelProfileScreen(username: 'ines.benali'),
    reducedMotion: true,
    modelsRepository: models,
  );
  await tester.pumpAndSettle();
}

Future<void> _scrollDown(WidgetTester tester, {int times = 8}) async {
  for (var i = 0; i < times; i++) {
    await tester.drag(
      find.byType(AppRefreshScrollView),
      const Offset(0, -2000),
    );
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets('the tagged looks open on a first page and read the next ones '
      'near the end, without a repeat', (tester) async {
    final models = _Tagged();
    await _pump(tester, models);
    expect(models.script.asked.first, isNull);

    await _scrollDown(tester);

    expect(models.script.asked, <String?>[null, '20', '40']);
    expect(_state(tester).items, hasLength(45));
    expect(_state(tester).items.map((l) => l.id).toSet(), hasLength(45));
  });

  testWidgets('a failed next page shows Try Again and the retry reads it', (
    tester,
  ) async {
    final models = _Tagged();
    models.script.failOnce = '20';
    await _pump(tester, models);
    await _scrollDown(tester, times: 3);

    expect(find.text('Try Again'), findsOneWidget);
    expect(_state(tester).items, hasLength(20));

    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    await _scrollDown(tester);
    expect(models.script.asked, <String?>[null, '20', '20', '40']);
    expect(_state(tester).items, hasLength(45));
  });

  testWidgets('pull to refresh reads the first page again', (tester) async {
    final models = _Tagged();
    await _pump(tester, models);
    await _scrollDown(tester);
    await tester.drag(find.byType(AppRefreshScrollView), const Offset(0, 9000));
    await tester.pumpAndSettle();
    final firsts = models.script.asked.where((c) => c == null).length;

    await tester.fling(
      find.byType(AppRefreshScrollView),
      const Offset(0, 400),
      1000,
    );
    await tester.pumpAndSettle();

    expect(models.script.asked.where((c) => c == null).length, firsts + 1);
  });
}
