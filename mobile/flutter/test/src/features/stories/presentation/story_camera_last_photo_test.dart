import 'dart:convert';
import 'dart:typed_data';

import 'package:apparule/src/core/media/latest_photo_service.dart';
import 'package:apparule/src/core/media/latest_photo_service_fake.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/features/stories/data/story_repository_fake.dart';
import 'package:apparule/src/features/stories/presentation/story_creator_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/in_memory_persistence.dart';
import '../../../../helpers/pump_app.dart';

final Uint8List _pixel = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAE'
  'hQGAhKmMIQAAAABJRU5ErkJggg==',
);

Future<void> _open(
  WidgetTester tester,
  LatestPhotoServiceFake photos,
  InMemoryPersistenceService store,
) async {
  tester.view
    ..physicalSize = const Size(393, 852)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpApp(
    const StoryCreatorScreen(),
    storyRepository: StoryRepositoryFake(),
    latestPhotoService: photos,
    persistenceService: store,
  );
  await tester.pump(const Duration(milliseconds: 100));
  await tester.pump(const Duration(milliseconds: 100));
}

Finder _tile(Finder matching) =>
    find.descendant(of: find.bySemanticsLabel('Gallery'), matching: matching);

void main() {
  testWidgets('a granted library fills the gallery tile with the photo', (
    tester,
  ) async {
    final photos = LatestPhotoServiceFake(photo: _pixel);
    await _open(tester, photos, InMemoryPersistenceService());
    expect(_tile(find.byType(Image)), findsOneWidget);
    expect(_tile(find.byIcon(AppIcons.image)), findsNothing);
  });

  testWidgets('limited access still shows the newest allowed photo', (
    tester,
  ) async {
    final photos = LatestPhotoServiceFake(
      access: LatestPhotoAccess.limited,
      photo: _pixel,
    );
    await _open(tester, photos, InMemoryPersistenceService());
    expect(_tile(find.byType(Image)), findsOneWidget);
  });

  testWidgets('a declined library keeps the gallery icon', (tester) async {
    final photos = LatestPhotoServiceFake(access: LatestPhotoAccess.denied);
    await _open(tester, photos, InMemoryPersistenceService());
    expect(_tile(find.byType(Image)), findsNothing);
    expect(_tile(find.byIcon(AppIcons.image)), findsOneWidget);
  });

  testWidgets('access is asked once across two camera opens', (tester) async {
    final photos = LatestPhotoServiceFake(photo: _pixel);
    final store = InMemoryPersistenceService();
    await _open(tester, photos, store);
    await tester.pumpWidget(const SizedBox());
    await _open(tester, photos, store);
    expect(photos.requests, 1);
    expect(_tile(find.byType(Image)), findsOneWidget);
  });
}
