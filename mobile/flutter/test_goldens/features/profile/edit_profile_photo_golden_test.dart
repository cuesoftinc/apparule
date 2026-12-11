import 'dart:async';
import 'dart:io';

import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/ui/avatar_cropper.dart';
import 'package:apparule/src/core/ui/sheet.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/features/profile/presentation/edit_profile_avatar.dart';
import 'package:apparule/src/features/profile/presentation/edit_profile_screen.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/golden_themes.dart';
import '../../helpers/screen_frame.dart';

/// The account whose photo the scenario steers: no photo at all, an upload
/// that never ends (held at 40 percent), or one that fails.
class _Profile extends ProfileRepositoryFake {
  _Profile({
    super.now,
    this.noPhoto = false,
    this.hold = false,
    this.fail = false,
  });

  final bool noPhoto;
  final bool hold;
  final bool fail;

  @override
  Future<Profile?> me() async {
    final me = await super.me();
    return noPhoto ? me?.copyWith(avatarUrl: null) : me;
  }

  @override
  Future<Profile> setAvatar(
    UploadSource photo, {
    void Function(double fraction)? onProgress,
  }) async {
    if (hold) {
      onProgress?.call(0.4);
      return Completer<Profile>().future;
    }
    if (fail) {
      throw ApiFailure(
        'The photo must be square.',
        status: 422,
        code: 'validation_failed',
      );
    }
    return super.setAvatar(photo, onProgress: onProgress);
  }
}

/// Edit Profile's photo: the form with and without a photo, the Change Photo
/// sheet, the upload under way, the upload that failed, and the crop step;
/// both themes.
void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);
  // A real file for the stand-in crop step to answer with, so the avatar can
  // show the chosen picture while it goes up.
  final cropped = File(
    '${Directory.systemTemp.path}/golden_cropped_avatar.jpg',
  );
  setUpAll(() {
    cropped.writeAsBytesSync(
      File('assets/seed/dev/social/avatars/akosua.b.jpg').readAsBytesSync(),
    );
  });

  final cropStep = avatarCropFlowProvider.overrideWithValue(
    (context, image) async => cropped.path,
  );
  // The golden harness has no app navigator with the app's l10n above it, so
  // the sheet's choice is made without drawing the modal route.
  final pickLibrary = avatarPhotoSheetFlowProvider.overrideWithValue(
    (context, {required hasPhoto}) async => AvatarPhotoChoice.library,
  );

  Widget form(
    _Profile profile, {
    List<Override> overrides = const <Override>[],
    Widget? above,
  }) => screenFrame(
    above == null
        ? const EditProfileScreen()
        : Stack(
            children: <Widget>[
              const EditProfileScreen(),
              Positioned.fill(child: above),
            ],
          ),
    profileRepository: profile,
    overrides: overrides,
  );

  Interaction changePhoto() => (tester) async {
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.text('Change Photo'));
    await tester.pump();
    await _decode(tester);
    return null;
  };

  themedGoldenTest(
    'Edit Profile with a photo and with none',
    fileName: 'edit_profile_photo',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'photo set',
          child: form(_Profile(now: () => pinned)),
        ),
        GoldenTestScenario(
          name: 'no photo',
          child: form(_Profile(now: () => pinned, noPhoto: true)),
        ),
      ],
    ),
  );

  themedGoldenTest(
    'Change Photo sheet',
    fileName: 'edit_profile_photo_sheet',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'photo set',
          child: form(
            _Profile(now: () => pinned),
            above: const _SheetOver(hasPhoto: true),
          ),
        ),
        GoldenTestScenario(
          name: 'no photo',
          child: form(
            _Profile(now: () => pinned, noPhoto: true),
            above: const _SheetOver(hasPhoto: false),
          ),
        ),
      ],
    ),
  );

  themedGoldenTest(
    'Edit Profile photo going up',
    fileName: 'edit_profile_photo_uploading',
    pumpBeforeTest: settleThenPrecache,
    whilePerforming: changePhoto(),
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'uploading',
          child: form(
            _Profile(now: () => pinned, hold: true),
            overrides: <Override>[cropStep, pickLibrary],
          ),
        ),
      ],
    ),
  );

  themedGoldenTest(
    'Edit Profile photo that failed',
    fileName: 'edit_profile_photo_failed',
    pumpBeforeTest: settleThenPrecache,
    whilePerforming: changePhoto(),
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'failed',
          child: form(
            _Profile(now: () => pinned, fail: true),
            overrides: <Override>[cropStep, pickLibrary],
          ),
        ),
      ],
    ),
  );

  themedGoldenTest(
    'Move and Scale crop step',
    fileName: 'avatar_crop_page',
    pumpBeforeTest: _decode,
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'crop',
          child: screenFrame(
            AvatarCropPage(
              image: FileImage(cropped),
            ),
          ),
        ),
      ],
    ),
  );
}

/// The Change Photo sheet drawn over the form, the way the modal route
/// presents it: dimmed ground, the sheet on the bottom edge.
class _SheetOver extends StatelessWidget {
  const _SheetOver({required this.hasPhoto});

  final bool hasPhoto;

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: <Widget>[
        const Positioned.fill(child: ColoredBox(color: kModalDim)),
        Align(
          alignment: Alignment.bottomCenter,
          child: Sheet(
            title: context.l10n.editProfilePhotoSheetTitle,
            bodyPadding: avatarPhotoSheetPadding,
            child: AvatarPhotoSheetBody(hasPhoto: hasPhoto, camera: true),
          ),
        ),
      ],
    );
  }
}

/// The chosen picture decodes outside the fake clock: wait for it in real
/// time, a frame at a time.
Future<void> _decode(WidgetTester tester) async {
  for (var i = 0; i < 8; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump(const Duration(milliseconds: 100));
  }
}
