import 'package:apparule/src/core/ui/choice_row.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/features/body/data/body_repository.dart';
import 'package:apparule/src/features/body/data/body_repository_fake.dart';
import 'package:apparule/src/features/body/domain/body_profile.dart';
import 'package:apparule/src/features/body/presentation/measure_portrait_view_model.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/domain/body_choice.dart';
import 'package:apparule/src/features/profile/presentation/body_settings_screen.dart';
import 'package:apparule/src/features/profile/presentation/settings_screen.dart';
import 'package:apparule/src/features/profile/presentation/settings_view_model.dart';
import 'package:apparule/src/features/tryon/domain/try_on_render.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/pump_app.dart';

/// Settings, Body (R118): the choice the body step asks, changeable here, and
/// the row on the Settings root that opens it.
void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);

  Future<ProviderContainer> pump(
    WidgetTester tester, {
    Widget screen = const BodySettingsScreen(),
    ProfileRepositoryFake? profile,
    BodyRepository? body,
  }) async {
    tester.view.physicalSize = const Size(390, 1800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    await tester.pumpApp(
      screen,
      profileRepository: profile ?? ProfileRepositoryFake(now: () => pinned),
      overrides: <Override>[
        if (body != null) bodyRepositoryProvider.overrideWithValue(body),
      ],
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(screen.runtimeType)),
    );
  }

  bool selected(WidgetTester tester, String title) => tester
      .widget<AppChoiceRow>(find.widgetWithText(AppChoiceRow, title))
      .selected;

  testWidgets('shows Woman, Man and Unisex Body with the account’s choice '
      'selected', (tester) async {
    await pump(tester);

    expect(find.text('Body'), findsWidgets);
    for (final text in <String>['Woman', 'Man', 'Unisex Body']) {
      expect(find.text(text), findsOneWidget, reason: text);
    }
    // The seeded account never chose: the Unisex body.
    expect(selected(tester, 'Unisex Body'), isTrue);
    expect(selected(tester, 'Woman'), isFalse);
    expect(selected(tester, 'Man'), isFalse);
  });

  testWidgets('choosing a body saves it on the account and moves the tick', (
    tester,
  ) async {
    final container = await pump(tester);

    await tester.tap(find.text('Man'));
    await tester.pumpAndSettle();

    expect(selected(tester, 'Man'), isTrue);
    expect(selected(tester, 'Unisex Body'), isFalse);
    final me = await container.read(profileRepositoryProvider).me();
    expect(me?.bodyChoice, BodyChoice.men);
  });

  testWidgets('a choice that fails to save puts the tick back', (tester) async {
    final profile = ProfileRepositoryFake(now: () => pinned);
    await pump(tester, profile: profile);
    profile.failNext = StateError('offline');

    await tester.tap(find.text('Woman'));
    await tester.pumpAndSettle();

    expect(selected(tester, 'Woman'), isFalse);
    expect(selected(tester, 'Unisex Body'), isTrue);
    expect((await profile.me())?.bodyChoice, BodyChoice.neutral);
  });

  testWidgets('a new choice makes the 3D body be read again', (tester) async {
    final body = _CountingBody();
    await pump(tester, body: body);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(BodySettingsScreen)),
    );
    // Something holds the body, as the Measure tab does while it is open.
    final held = container.listen(body3dProvider, (_, _) {});
    addTearDown(held.close);
    await container.read(body3dProvider.future);
    final before = body.reads;

    await tester.tap(find.text('Woman'));
    await tester.pumpAndSettle();

    expect(body.reads, greaterThan(before));
  });

  test('a choice made before the account was read is kept', () async {
    final profile = ProfileRepositoryFake(now: () => pinned);
    final container = ProviderContainer(
      overrides: <Override>[
        profileRepositoryProvider.overrideWithValue(profile),
      ],
    );
    addTearDown(container.dispose);
    final held = container.listen(settingsViewModelProvider, (_, _) {});
    addTearDown(held.close);

    await container
        .read(settingsViewModelProvider.notifier)
        .setBodyChoice(BodyChoice.women);

    expect((await profile.me())?.bodyChoice, BodyChoice.women);
    expect(
      (await container.read(settingsViewModelProvider.future))?.bodyChoice,
      BodyChoice.women,
    );
  });

  test('changing the body drops the portrait held in memory, so the Measure '
      'picture is made again for the new body', () async {
    final profile = ProfileRepositoryFake(now: () => pinned);
    final container = ProviderContainer(
      overrides: <Override>[
        profileRepositoryProvider.overrideWithValue(profile),
      ],
    );
    addTearDown(container.dispose);
    final held = container.listen(settingsViewModelProvider, (_, _) {});
    addTearDown(held.close);
    await container.read(settingsViewModelProvider.future);
    final cache = container.read(measurePortraitCacheProvider)
      ..latest = const TryOnRender.ready(imageUrl: 'https://p.test/women.png');

    await container
        .read(settingsViewModelProvider.notifier)
        .setBodyChoice(BodyChoice.men);
    expect(cache.latest, isNull);

    // The same body again keeps the picture: nothing changed.
    cache.latest = const TryOnRender.ready(imageUrl: 'https://p.test/men.png');
    await container
        .read(settingsViewModelProvider.notifier)
        .setBodyChoice(BodyChoice.men);
    expect(cache.latest?.imageUrl, 'https://p.test/men.png');
  });

  testWidgets('the Settings root lists Body with the body chosen, and opens '
      'the page', (tester) async {
    await pump(
      tester,
      screen: const SettingsScreen(),
      profile: ProfileRepositoryFake(now: () => pinned),
    );

    final row = find.widgetWithText(AppFlatRow, 'Body');
    expect(row, findsOneWidget);
    expect(find.text('The body your 3D models show'), findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.text('Unisex Body')),
      findsOneWidget,
    );
  });
}

class _CountingBody implements BodyRepository {
  int reads = 0;

  @override
  Future<Body3DModel?> body3d() async {
    reads++;
    return kSampleBody3D;
  }

  @override
  Future<BodyProfile?> currentBody() async => null;
}
