import 'dart:async';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/ui/app_icons.dart';
import 'package:apparule/src/core/ui/avatar.dart';
import 'package:apparule/src/core/ui/ui_kit.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/feed/data/media_picker_service_fake.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/edit_profile_avatar.dart';
import 'package:apparule/src/features/profile/presentation/edit_profile_screen.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/boot_app.dart';

/// The fake account whose photo calls the test steers: each upload waits on
/// [gate] when one is set, reports [progress], and fails with the next of
/// [failures] while there are any.
class _ScriptedProfile extends ProfileRepositoryFake {
  _ScriptedProfile({super.now});

  final List<UploadSource> uploads = <UploadSource>[];
  int removals = 0;
  final List<Object> failures = <Object>[];
  Completer<void>? gate;
  double? progress;

  @override
  Future<Profile> setAvatar(
    UploadSource photo, {
    void Function(double fraction)? onProgress,
  }) async {
    uploads.add(photo);
    final shown = progress;
    if (shown != null) onProgress?.call(shown);
    await gate?.future;
    if (failures.isNotEmpty) {
      Error.throwWithStackTrace(failures.removeAt(0), StackTrace.current);
    }
    return super.setAvatar(photo, onProgress: onProgress);
  }

  @override
  Future<Profile> removeAvatar() async {
    removals++;
    await gate?.future;
    if (failures.isNotEmpty) {
      Error.throwWithStackTrace(failures.removeAt(0), StackTrace.current);
    }
    return super.removeAvatar();
  }
}

/// The picture the stand-in crop step was asked to crop, and the file it
/// answers with.
class _CropCalls {
  final List<ImageProvider<Object>> images = <ImageProvider<Object>>[];
  String? answer = '/tmp/cropped-avatar.jpg';

  Override get override =>
      avatarCropFlowProvider.overrideWithValue((context, image) async {
        images.add(image);
        return answer;
      });
}

/// Edit Profile's photo: Change Photo under the large avatar, the sheet, the
/// crop step, the upload with its progress and its failure with Retry, and
/// Remove Photo.
void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);

  Future<_ScriptedProfile> boot(
    WidgetTester tester, {
    _CropCalls? crop,
    MediaPickerService? picker,
    bool withPhoto = true,
    Size size = const Size(390, 1600),
    bool realCrop = false,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final repository = _ScriptedProfile(now: () => pinned);
    if (!withPhoto) await repository.removeAvatar();
    repository.removals = 0;
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      profileRepository: repository,
      mediaPickerService: picker,
      overrides: <Override>[if (!realCrop) (crop ?? _CropCalls()).override],
    );
    routerOf(tester).go(const EditProfileRoute().location);
    await tester.pumpAndSettle();
    return repository;
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(find.text('Change Photo'));
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String row) async {
    await openSheet(tester);
    await tester.tap(find.text(row));
    await tester.pumpAndSettle();
  }

  Avatar avatar(WidgetTester tester) =>
      tester.widget<Avatar>(find.byType(Avatar).first);

  bool changePhotoEnabled(WidgetTester tester) =>
      tester
          .widget<AppTapArea>(
            find.ancestor(
              of: find.text('Change Photo'),
              matching: find.byType(AppTapArea),
            ),
          )
          .onPressed !=
      null;

  testWidgets('the large avatar sits centred at the top of the form with '
      'Change Photo under it', (tester) async {
    await boot(tester);

    expect(find.text('Change Photo'), findsOneWidget);
    final photo = tester.getRect(find.byType(Avatar).first);
    expect(photo.width, 96);
    expect(photo.center.dx, closeTo(195, 0.5));
    final action = tester.getRect(find.text('Change Photo'));
    expect(action.top, greaterThan(photo.bottom));
    expect(action.center.dx, closeTo(195, 0.5));
    expect(
      tester.getRect(find.text('Display Name')).top,
      greaterThan(action.bottom),
    );
  });

  testWidgets('the sheet offers the library, the camera and Remove Photo '
      'when a photo is set', (tester) async {
    await boot(tester);
    await openSheet(tester);

    expect(find.text('Profile Photo'), findsOneWidget);
    expect(find.text('Choose from Library'), findsOneWidget);
    expect(find.text('Take Photo'), findsOneWidget);
    expect(find.text('Remove Photo'), findsOneWidget);
    expect(find.byIcon(AppIcons.trash), findsOneWidget);
  });

  testWidgets('with no photo set the sheet has no Remove Photo', (
    tester,
  ) async {
    await boot(tester, withPhoto: false);
    await openSheet(tester);

    expect(find.text('Choose from Library'), findsOneWidget);
    expect(find.text('Take Photo'), findsOneWidget);
    expect(find.text('Remove Photo'), findsNothing);
  });

  testWidgets('a phone with no camera to ask for is not offered Take Photo', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await boot(tester);
    await openSheet(tester);

    expect(find.text('Choose from Library'), findsOneWidget);
    expect(find.text('Take Photo'), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('choosing from the library crops, uploads, saves the photo '
      'and says so', (tester) async {
    final crop = _CropCalls();
    final repository = await boot(tester, crop: crop);

    await choose(tester, 'Choose from Library');

    expect(crop.images, hasLength(1));
    expect(
      crop.images.single,
      isA<AssetImage>().having(
        (i) => i.assetName,
        'asset',
        'assets/seed/dev${MediaPickerServiceFake.samplePool.first}',
      ),
    );
    expect(repository.uploads.single.path, '/tmp/cropped-avatar.jpg');
    expect(find.text('Profile photo updated'), findsOneWidget);
    expect((await repository.me())!.avatarUrl, '/tmp/cropped-avatar.jpg');
    // The avatar shows the saved photo, and the account every other screen
    // reads is the new one.
    expect(avatar(tester).image, isA<FileImage>());
    final container = ProviderScope.containerOf(
      tester.element(find.byType(EditProfileScreen)),
    );
    final viewer = await container.read(signedInViewerProvider.future);
    expect(viewer.avatarUrl, '/tmp/cropped-avatar.jpg');
  });

  testWidgets('Take Photo goes to the camera, then the same crop and '
      'upload', (tester) async {
    final crop = _CropCalls();
    final picker = MediaPickerServiceFake()
      ..enqueue(const <PickedMedia>[
        PickedMedia(
          url: '/social/looks/ytc-varsity.jpg',
          sizeBytes: 2048,
          mimeType: 'image/jpeg',
        ),
      ]);
    final repository = await boot(tester, crop: crop, picker: picker);

    await choose(tester, 'Take Photo');

    expect(
      (crop.images.single as AssetImage).assetName,
      'assets/seed/dev/social/looks/ytc-varsity.jpg',
    );
    expect(repository.uploads, hasLength(1));
  });

  testWidgets('a cancelled crop uploads nothing and changes nothing', (
    tester,
  ) async {
    final crop = _CropCalls()..answer = null;
    final repository = await boot(tester, crop: crop);
    final before = (await repository.me())!.avatarUrl;

    await choose(tester, 'Choose from Library');

    expect(crop.images, hasLength(1));
    expect(repository.uploads, isEmpty);
    expect((await repository.me())!.avatarUrl, before);
    expect(find.text('Profile photo updated'), findsNothing);
  });

  testWidgets('a photo of the wrong type or over 10 MB is turned away before '
      'the crop', (tester) async {
    final crop = _CropCalls();
    final picker = MediaPickerServiceFake()
      ..enqueue(const <PickedMedia>[
        PickedMedia(
          url: '/social/looks/ytc-varsity.jpg',
          sizeBytes: 2048,
          mimeType: 'image/gif',
        ),
      ])
      ..enqueue(const <PickedMedia>[
        PickedMedia(
          url: '/social/looks/ytc-varsity.jpg',
          sizeBytes: 11 * 1024 * 1024,
          mimeType: 'image/jpeg',
        ),
      ]);
    final repository = await boot(tester, crop: crop, picker: picker);

    await choose(tester, 'Choose from Library');
    expect(find.text('Images must be JPEG, PNG, or WebP'), findsOneWidget);
    await tester.pumpAndSettle(const Duration(seconds: 6));
    await choose(tester, 'Choose from Library');
    expect(find.text('Images must be 10 MB or smaller'), findsOneWidget);

    expect(crop.images, isEmpty);
    expect(repository.uploads, isEmpty);
  });

  testWidgets('while it goes up the avatar shows the picture and the '
      'progress, and Change Photo waits', (tester) async {
    final repository = await boot(tester);
    repository
      ..gate = Completer<void>()
      ..progress = 0.4;

    await tester.tap(find.text('Change Photo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose from Library'));
    await tester.pump();
    await tester.pump();

    expect(find.text('Uploading photo…'), findsOneWidget);
    final ring = tester.widget<CircularProgressIndicator>(
      find.byType(CircularProgressIndicator),
    );
    expect(ring.value, 0.4);
    expect(avatar(tester).image, isA<FileImage>());
    expect(changePhotoEnabled(tester), isFalse);

    repository.gate!.complete();
    await tester.pumpAndSettle();

    expect(find.text('Uploading photo…'), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(changePhotoEnabled(tester), isTrue);
    expect(find.text('Profile photo updated'), findsOneWidget);
  });

  testWidgets('a failed upload says why, keeps the form as typed, and '
      'Retry sends the same photo again', (tester) async {
    final repository = await boot(tester);
    repository.failures.add(
      ApiFailure(
        'The photo must be square.',
        status: 422,
        code: 'validation_failed',
      ),
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Temitope Adeyemi'),
      'Temitope A.',
    );
    final before = (await repository.me())!.avatarUrl;

    await choose(tester, 'Choose from Library');

    expect(find.text('The photo must be square.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Profile photo updated'), findsNothing);
    // The form and the saved photo are as they were.
    expect(find.widgetWithText(TextField, 'Temitope A.'), findsOneWidget);
    expect((await repository.me())!.avatarUrl, before);
    expect(changePhotoEnabled(tester), isTrue);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();

    expect(repository.uploads, hasLength(2));
    expect(repository.uploads.last.path, repository.uploads.first.path);
    expect(find.text('Retry'), findsNothing);
    expect(find.text('Profile photo updated'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Temitope A.'), findsOneWidget);
    expect((await repository.me())!.avatarUrl, '/tmp/cropped-avatar.jpg');
  });

  testWidgets('a failure the API does not explain gets the plain try again, '
      'and uploads that are off say so', (tester) async {
    final repository = await boot(tester);
    repository.failures
      ..add(StateError('offline'))
      ..add(
        ApiFailure('HTTP 503', status: 503, code: 'capability_unavailable'),
      );

    await choose(tester, 'Choose from Library');
    expect(find.text('Couldn’t upload your photo. Try again.'), findsOneWidget);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(
      find.text('Photo uploads are unavailable right now. Try again later.'),
      findsOneWidget,
    );
    expect(find.text('Retry'), findsOneWidget);
  });

  testWidgets('Remove Photo sends null and the initials come back', (
    tester,
  ) async {
    final repository = await boot(tester);
    expect(avatar(tester).image, isNotNull);

    await choose(tester, 'Remove Photo');

    expect(repository.removals, 1);
    expect((await repository.me())!.avatarUrl, isNull);
    expect(avatar(tester).image, isNull);
    expect(find.text('TA'), findsOneWidget);
    expect(find.text('Profile photo removed'), findsOneWidget);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(EditProfileScreen)),
    );
    expect(
      (await container.read(signedInViewerProvider.future)).avatarUrl,
      isNull,
    );
    // The sheet no longer offers it.
    await tester.pumpAndSettle(const Duration(seconds: 6));
    await openSheet(tester);
    expect(find.text('Remove Photo'), findsNothing);
  });

  testWidgets('a photo that cannot be removed says so and keeps it', (
    tester,
  ) async {
    final repository = await boot(tester);
    repository.failures.add(StateError('offline'));
    final before = (await repository.me())!.avatarUrl;

    await choose(tester, 'Remove Photo');

    expect(find.text('Couldn’t remove your photo. Try again.'), findsOneWidget);
    expect((await repository.me())!.avatarUrl, before);
    expect(avatar(tester).image, isNotNull);
  });

  testWidgets('Save Changes still saves the form after a new photo', (
    tester,
  ) async {
    final repository = await boot(tester);
    await choose(tester, 'Choose from Library');
    await tester.pumpAndSettle(const Duration(seconds: 6));

    await tester.enterText(
      find.widgetWithText(TextField, 'Temitope Adeyemi'),
      'Temitope A.',
    );
    await tester.tap(find.text('Save Changes'));
    await tester.pumpAndSettle();

    final me = (await repository.me())!;
    expect(me.displayName, 'Temitope A.');
    expect(me.avatarUrl, '/tmp/cropped-avatar.jpg');
  });

  testWidgets('on an iPad window the avatar sits centred above the two '
      'columns', (tester) async {
    await boot(tester, size: const Size(1133, 744));

    final photo = tester.getRect(find.byType(Avatar).first);
    expect(photo.width, 96);
    expect(find.text('Change Photo'), findsOneWidget);
    expect(
      tester.getRect(find.text('Change Photo')).top,
      greaterThan(photo.bottom),
    );
    expect(
      tester.getRect(find.text('Display Name')).top,
      greaterThan(tester.getRect(find.text('Change Photo')).bottom),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('at large text the action and the sheet rows stay whole', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await boot(tester);
    await openSheet(tester);

    expect(find.text('Choose from Library'), findsOneWidget);
    expect(find.text('Remove Photo'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('with the real crop step: pick, Move and Scale, Choose, then '
      'the square JPEG goes up', (tester) async {
    final repository = await boot(tester, realCrop: true);

    await tester.tap(find.text('Change Photo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Choose from Library'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('Move and Scale'), findsOneWidget);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    await tester.pump();

    await tester.tap(find.text('Choose'));
    for (
      var i = 0;
      i < 60 && find.text('Move and Scale').evaluate().isNotEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();

    expect(find.text('Move and Scale'), findsNothing);
    expect(repository.uploads, hasLength(1));
    expect(repository.uploads.single.path, endsWith('/avatar.jpg'));
    expect(find.text('Profile photo updated'), findsOneWidget);
  });
}
