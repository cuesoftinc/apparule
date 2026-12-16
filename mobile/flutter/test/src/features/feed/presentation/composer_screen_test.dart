import 'dart:async';

import 'package:apparule/src/core/data/upload_failure.dart';
import 'package:apparule/src/core/ui/app_switch.dart';
import 'package:apparule/src/core/ui/header.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/feed/data/media_picker_service_fake.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/media_refusal.dart';
import 'package:apparule/src/features/feed/domain/post.dart';
import 'package:apparule/src/features/feed/presentation/composer_screen.dart';
import 'package:apparule/src/features/feed/presentation/home_screen.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/profile/data/profile_repository_fake.dart';
import 'package:apparule/src/features/profile/domain/profile.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/capabilities_override.dart';
import '../../../../helpers/top_bar_action.dart';

/// C15 — the designer post composer (canvas 551:2866 / 551:4152 / 552:2):
/// the empty state disarms Post and voices the media contract; adding
/// photos rides the `MediaPickerService` seam (bundled §6 samples);
/// publish walks the uploading state (per-tile strips + loading CTA +
/// null-locked inputs) through `runAction` — a failed publish toasts and
/// KEEPS the draft (CLASS 4), a successful one lands the author on the
/// feed the new post now leads.

void main() {
  const caption = 'Agbada set — brocade, relaxed fit.';

  Future<void> bootToComposer(
    WidgetTester tester, {
    MediaPickerServiceFake? mediaPicker,
    PostRepositoryFake? postRepository,
    MeasurementRepositoryFake? measurementRepository,
    ProfileRepositoryFake? profileRepository,
    List<Override> overrides = const <Override>[],
  }) async {
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      // The designer perspective (the chooser's C15 gate) — the seeded
      // §6 viewer stays the post author.
      earningsRepository: EarningsRepositoryFake(
        viewer: 'maisonadaora',
        resolveDelay: Duration.zero,
      ),
      mediaPickerService: mediaPicker,
      postRepository: postRepository,
      measurementRepository: measurementRepository,
      profileRepository: profileRepository,
      overrides: overrides,
    );
    routerOf(tester).go(const ComposerRoute().location);
    await tester.pumpAndSettle();
  }

  Future<void> addPhotosAndCaption(WidgetTester tester) async {
    await tester.tap(find.text('Add Photos'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, caption);
    await tester.pump();
  }

  testWidgets('the empty composer disarms Post and voices the media '
      'contract (canvas 551:2866)', (tester) async {
    await bootToComposer(tester);

    expect(find.text('New Post'), findsOneWidget);
    expect(find.text('Photos (0/10)'), findsOneWidget);
    expect(find.text('Add Photos'), findsOneWidget);
    expect(
      find.text('Up to 10 photos — JPEG, PNG or WebP, 10 MB max.'),
      findsOneWidget,
    );
    expect(find.text('Caption'), findsOneWidget);
    expect(find.text('Attach Measurement Snapshot'), findsOneWidget);
    // The differentiator toggle is ON by default.
    expect(tester.widget<AppSwitch>(find.byType(AppSwitch)).value, isTrue);
    expect(topBarActionEnabled(tester, 'Post'), isFalse);
  });

  testWidgets('photos alone do not arm Post — the caption is required; '
      'both together arm it', (tester) async {
    await bootToComposer(tester);

    await tester.tap(find.text('Add Photos'));
    await tester.pumpAndSettle();

    // The fake picker serves the canvas ready-frame's 3 samples.
    expect(find.text('Photos (3/10)'), findsOneWidget);
    expect(topBarActionEnabled(tester, 'Post'), isFalse);

    await tester.enterText(find.byType(TextField).first, caption);
    await tester.pump();
    expect(topBarActionEnabled(tester, 'Post'), isTrue);

    // Caption cleared → Post disarms again (the gate re-evaluates).
    await tester.enterText(find.byType(TextField).first, '   ');
    await tester.pump();
    expect(topBarActionEnabled(tester, 'Post'), isFalse);
  });

  testWidgets('Post waits for the photos to upload, a failed upload says why '
      'with Retry, and Post arms once they are up', (tester) async {
    final sending = Completer<void>();
    final posts = PostRepositoryFake()
      ..earlyUploads.addAll(<Object>[
        sending.future,
        UploadFailure(
          UploadFailureKind.unavailable,
          status: 503,
          code: 'service_unavailable',
          details: <String, Object?>{'reason': 'moderation_unavailable'},
        ),
      ]);
    await bootToComposer(tester, postRepository: posts);
    await addPhotosAndCaption(tester);

    expect(find.text('Wait for your photos to upload.'), findsOneWidget);
    expect(topBarActionEnabled(tester, 'Post'), isFalse);

    // The first batch is superseded only by a new set; this one fails.
    sending.complete();
    await tester.pumpAndSettle();
    expect(topBarActionEnabled(tester, 'Post'), isTrue);

    await tester.tap(find.bySemanticsLabel('Remove photo 3'));
    await tester.pumpAndSettle();
    expect(
      find.text('A photo didn’t upload. Retry it to publish.'),
      findsOneWidget,
    );
    expect(
      find.text(
        'Uploads are temporarily unavailable, so nothing was stored. '
        'Try again in a minute.',
      ),
      findsOneWidget,
    );
    expect(find.textContaining('back online'), findsNothing);
    expect(topBarActionEnabled(tester, 'Post'), isFalse);

    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Retry'), findsNothing);
    expect(topBarActionEnabled(tester, 'Post'), isTrue);
    expect(posts.earlyUploadCalls, 3);
  });

  testWidgets('a remove dot drops its tile and the count follows', (
    tester,
  ) async {
    await bootToComposer(tester);
    await tester.tap(find.text('Add Photos'));
    await tester.pumpAndSettle();

    await tester.tap(find.bySemanticsLabel('Remove photo 1'));
    await tester.pump();

    expect(find.text('Photos (2/10)'), findsOneWidget);
  });

  testWidgets('publish walks the uploading state — per-tile strips, '
      'loading CTA, null-locked inputs — then lands the post at the top '
      'of the feed', (tester) async {
    await bootToComposer(tester);
    await addPhotosAndCaption(tester);

    await tester.tap(topBarAction('Post'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    // Canvas 552:2 — every tile carries the strip, the top bar Post keeps
    // its dimmed busy face (no spinner, so assert the widget's loading flag
    // directly).
    expect(find.text('Uploading…'), findsNWidgets(3));
    expect(
      tester.widget<AppTopBarAction>(topBarAction('Post')).loading,
      isTrue,
    );
    // Null-handler locks: the remove dot ignores taps mid-flight…
    await tester.tap(find.bySemanticsLabel('Remove photo 1'));
    await tester.pump();
    expect(find.text('Photos (3/10)'), findsOneWidget);
    // …and the snapshot switch renders disabled.
    expect(tester.widget<AppSwitch>(find.byType(AppSwitch)).onChanged, isNull);

    // The busy Post has no running animation to keep frames coming, so the
    // clock is moved past the fake's 900 ms upload explicitly.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    // Success → the author lands on the feed the post now leads.
    expect(find.byType(HomeScreen), findsOneWidget);
    expect(find.textContaining('Agbada set', findRichText: true), findsWidgets);
  });

  testWidgets('the garment length is optional, a wrong one holds Post, and a '
      'good one is sent with the post', (tester) async {
    final postRepository = PostRepositoryFake(uploadDelay: Duration.zero);
    await bootToComposer(tester, postRepository: postRepository);
    await addPhotosAndCaption(tester);
    expect(find.text('Garment length (cm)'), findsOneWidget);
    expect(topBarActionEnabled(tester, 'Post'), isTrue);

    final length = find.byType(TextField).last;
    await tester.ensureVisible(length);
    await tester.enterText(length, '12');
    await tester.pump();
    expect(find.text('Garment length must be 20 to 300 cm.'), findsOneWidget);
    expect(topBarActionEnabled(tester, 'Post'), isFalse);

    await tester.enterText(length, '142,5');
    await tester.pump();
    expect(topBarActionEnabled(tester, 'Post'), isTrue);
    await tester.tap(topBarAction('Post'));
    await tester.pumpAndSettle();
    expect(postRepository.publishedGarmentLengthCm, 142.5);
  });

  testWidgets('a failed publish toasts and KEEPS the draft — media, '
      'caption and screen all survive (CLASS 4 failNext)', (tester) async {
    final postRepository = PostRepositoryFake(uploadDelay: Duration.zero);
    await bootToComposer(tester, postRepository: postRepository);
    await addPhotosAndCaption(tester);

    postRepository.failNext = Exception('server 500');
    await tester.tap(topBarAction('Post'));
    await tester.pumpAndSettle();

    expect(find.text('Something went wrong — try again.'), findsOneWidget);
    expect(find.byType(ComposerScreen), findsOneWidget);
    expect(find.text('Photos (3/10)'), findsOneWidget);
    expect(find.text(caption), findsOneWidget);
    // The seam disarmed — the retry is armed and would succeed.
    expect(postRepository.failNext, isNull);
    expect(topBarActionEnabled(tester, 'Post'), isTrue);
  });

  // The fake picker's first three samples are w16, w17 and w18.
  const refusedUrl = '/social/looks/iyabo-agbada-royal.jpg';
  const unsureSentence =
      "We couldn't tell if this photo shows fashion. You can ask us to look.";

  testWidgets('a refused photo reads Not accepted, says why in the '
      "gateway's words and disarms Post; nothing is published "
      '(upload gate)', (tester) async {
    final postRepository = PostRepositoryFake(uploadDelay: Duration.zero)
      ..gateRefusals[refusedUrl] = const MediaRefusal(
        code: 'refused_not_fashion',
        message: 'This photo does not show fashion.',
      );
    await bootToComposer(tester, postRepository: postRepository);
    await addPhotosAndCaption(tester);

    await tester.tap(topBarAction('Post'));
    await tester.pumpAndSettle();

    expect(find.byType(ComposerScreen), findsOneWidget);
    expect(find.text('Not accepted'), findsOneWidget);
    expect(find.text('Photo 2'), findsOneWidget);
    expect(find.text('This photo does not show fashion.'), findsOneWidget);
    // A refusal is an answer, not a failure: no toast, the draft stays.
    expect(find.text('Something went wrong — try again.'), findsNothing);
    expect(find.text('Photos (3/10)'), findsOneWidget);
    expect(find.text(caption), findsOneWidget);
    // Not fashion and unsafe photos cannot be appealed.
    expect(find.text('Ask for Review'), findsNothing);
    expect(topBarActionEnabled(tester, 'Post'), isFalse);
    final feed = await postRepository.homeFeed();
    expect(feed.where((post) => post.caption == caption), isEmpty);
  });

  testWidgets('a refusal that names no photo is said in a toast and pins '
      'nothing when there are several photos', (tester) async {
    final postRepository = _UnindexedRefusal(
      const MediaRefusal(
        code: 'refused_not_fashion',
        message: 'This upload does not show fashion.',
      ),
    );
    await bootToComposer(tester, postRepository: postRepository);
    await addPhotosAndCaption(tester);

    await tester.tap(topBarAction('Post'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.byType(ComposerScreen), findsOneWidget);
    expect(find.text('This upload does not show fashion.'), findsOneWidget);
    expect(find.text('Not accepted'), findsNothing);
    expect(find.text('Photos (3/10)'), findsOneWidget);
    expect(find.text(caption), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('a refusal that names no photo pins on a lone photo', (
    tester,
  ) async {
    final postRepository = _UnindexedRefusal(
      const MediaRefusal(
        code: 'refused_not_fashion',
        message: 'This upload does not show fashion.',
      ),
    );
    await bootToComposer(
      tester,
      postRepository: postRepository,
      mediaPicker: MediaPickerServiceFake(batchSize: 1),
    );
    await addPhotosAndCaption(tester);

    await tester.tap(topBarAction('Post'));
    await tester.pumpAndSettle();

    expect(find.text('Not accepted'), findsOneWidget);
    expect(find.text('Photo 1'), findsOneWidget);
    expect(topBarActionEnabled(tester, 'Post'), isFalse);
  });

  testWidgets('removing the refused photo re-arms Post and the next '
      'publish goes out', (tester) async {
    final postRepository = PostRepositoryFake(uploadDelay: Duration.zero)
      ..gateRefusals[refusedUrl] = const MediaRefusal(
        code: 'refused_unsafe',
        message: 'This photo is not allowed.',
      );
    await bootToComposer(tester, postRepository: postRepository);
    await addPhotosAndCaption(tester);
    await tester.tap(topBarAction('Post'));
    await tester.pumpAndSettle();
    expect(topBarActionEnabled(tester, 'Post'), isFalse);

    await tester.tap(find.bySemanticsLabel('Remove photo 2'));
    await tester.pump();

    expect(find.text('Not accepted'), findsNothing);
    expect(find.text('This photo is not allowed.'), findsNothing);
    expect(find.text('Photos (2/10)'), findsOneWidget);
    expect(topBarActionEnabled(tester, 'Post'), isTrue);

    await tester.tap(topBarAction('Post'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
  });

  testWidgets('an unsure photo offers Ask for Review: it sends the '
      "refusal's token once and then says it was sent", (tester) async {
    final postRepository = PostRepositoryFake(uploadDelay: Duration.zero)
      ..gateRefusals[refusedUrl] = const MediaRefusal(
        code: 'refused_unsure',
        message: unsureSentence,
        appealToken: 'appeal-tok-1',
      );
    await bootToComposer(tester, postRepository: postRepository);
    await addPhotosAndCaption(tester);
    await tester.tap(topBarAction('Post'));
    await tester.pumpAndSettle();

    expect(find.text(unsureSentence), findsOneWidget);
    expect(find.text('Ask for Review'), findsOneWidget);
    expect(postRepository.reviewRequests, isEmpty);

    await tester.tap(find.text('Ask for Review'));
    await tester.pumpAndSettle();

    expect(postRepository.reviewRequests, <String>{'appeal-tok-1'});
    expect(
      find.text('Sent for review. Remove this photo to carry on.'),
      findsOneWidget,
    );
    expect(find.text('Ask for Review'), findsNothing);
    // Asking does not clear the refusal: Post stays disarmed.
    expect(find.text('Not accepted'), findsOneWidget);
    expect(topBarActionEnabled(tester, 'Post'), isFalse);
  });

  testWidgets('a failed Ask for Review says so in place and can be tried '
      'again (no toast)', (tester) async {
    final postRepository = PostRepositoryFake(uploadDelay: Duration.zero)
      ..gateRefusals[refusedUrl] = const MediaRefusal(
        code: 'refused_unsure',
        message: unsureSentence,
        appealToken: 'appeal-tok-2',
      );
    await bootToComposer(tester, postRepository: postRepository);
    await addPhotosAndCaption(tester);
    await tester.tap(topBarAction('Post'));
    await tester.pumpAndSettle();

    postRepository.failNext = Exception('network down');
    await tester.tap(find.text('Ask for Review'));
    await tester.pumpAndSettle();

    expect(find.text('Couldn’t send it. Try again.'), findsOneWidget);
    expect(find.text('Something went wrong — try again.'), findsNothing);
    expect(postRepository.reviewRequests, isEmpty);
    expect(find.text('Ask for Review'), findsOneWidget);

    await tester.tap(find.text('Ask for Review'));
    await tester.pumpAndSettle();

    expect(postRepository.reviewRequests, <String>{'appeal-tok-2'});
    expect(
      find.text('Sent for review. Remove this photo to carry on.'),
      findsOneWidget,
    );
    expect(find.text('Couldn’t send it. Try again.'), findsNothing);
  });

  testWidgets('pick rejections voice the FIRST violation and keep the '
      'accepted set (type → size → count ordering)', (tester) async {
    final mediaPicker = MediaPickerServiceFake()
      ..enqueue(const <PickedMedia>[
        PickedMedia(
          url: '/social/looks/adaora-lace-aso-ebi.jpg',
          sizeBytes: 11 * 1024 * 1024,
          mimeType: 'image/jpeg',
        ),
        PickedMedia(
          url: '/social/looks/iyabo-agbada-royal.jpg',
          sizeBytes: 1024,
          mimeType: 'image/jpeg',
        ),
      ])
      ..enqueue(const <PickedMedia>[
        PickedMedia(
          url: '/social/looks/aisha-linen-kaftan.jpg',
          sizeBytes: 1024,
          mimeType: 'image/heic',
        ),
      ]);
    await bootToComposer(tester, mediaPicker: mediaPicker);

    // Oversize + valid: the valid one lands, the size copy toasts.
    await tester.tap(find.text('Add Photos'));
    await tester.pumpAndSettle();
    expect(find.text('Images must be 10 MB or smaller'), findsOneWidget);
    expect(find.text('Photos (1/10)'), findsOneWidget);

    // Wrong type: rejected with the web copy, count holds.
    await tester.tap(find.bySemanticsLabel('Add Photos'));
    await tester.pumpAndSettle();
    expect(find.text('Images must be JPEG, PNG, or WebP'), findsOneWidget);
    expect(find.text('Photos (1/10)'), findsOneWidget);
  });

  testWidgets('an overflowing selection caps at 10, voices the count '
      'copy, and retires the add affordance', (tester) async {
    final mediaPicker = MediaPickerServiceFake()
      ..enqueue(<PickedMedia>[
        for (var i = 0; i < 11; i++)
          PickedMedia(
            url: MediaPickerServiceFake
                .samplePool[i % MediaPickerServiceFake.samplePool.length],
            sizeBytes: 1024,
            mimeType: 'image/jpeg',
          ),
      ]);
    await bootToComposer(tester, mediaPicker: mediaPicker);

    await tester.tap(find.text('Add Photos'));
    await tester.pumpAndSettle();

    expect(find.text('Posts carry at most 10 images'), findsOneWidget);
    expect(find.text('Photos (10/10)'), findsOneWidget);
    expect(find.bySemanticsLabel('Add Photos'), findsNothing);
  });

  testWidgets('the snapshot toggle ON stamps the vault-latest session '
      'ref; toggled OFF the post carries none', (tester) async {
    final postRepository = PostRepositoryFake(uploadDelay: Duration.zero);
    final measurementRepository = MeasurementRepositoryFake();
    await bootToComposer(
      tester,
      postRepository: postRepository,
      measurementRepository: measurementRepository,
    );
    final newestSessionId = await tester.runAsync(() async {
      final sessions = await measurementRepository.vaultSessions();
      return sessions.first.id;
    });

    await addPhotosAndCaption(tester);
    await tester.tap(topBarAction('Post'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);

    var feed = await tester.runAsync(postRepository.homeFeed);
    expect(feed!.first.snapshotSessionId, newestSessionId);
    // Required alt text defaulted per design.md §5.
    expect(feed.first.media.first.altText, 'Outfit by Temitope Adeyemi');

    // Second publish with the toggle OFF.
    unawaited(routerOf(tester).push(const ComposerRoute().location));
    await tester.pumpAndSettle();
    await addPhotosAndCaption(tester);
    await tester.tap(find.byType(AppSwitch));
    await tester.pump();
    await tester.tap(topBarAction('Post'));
    await tester.pumpAndSettle();

    feed = await tester.runAsync(postRepository.homeFeed);
    expect(feed!.first.snapshotSessionId, isNull);
  });

  /// Publishes with [report] and checks no toggle is drawn and none is sent.
  Future<void> expectNoSnapshot(WidgetTester tester, Override report) async {
    final postRepository = PostRepositoryFake(uploadDelay: Duration.zero);
    await bootToComposer(
      tester,
      postRepository: postRepository,
      overrides: <Override>[report],
    );

    expect(find.text('Attach Measurement Snapshot'), findsNothing);
    expect(find.byType(AppSwitch), findsNothing);

    // The seeded vault has sessions, yet nothing is attached.
    await addPhotosAndCaption(tester);
    await tester.tap(topBarAction('Post'));
    await tester.pumpAndSettle();
    expect(find.byType(HomeScreen), findsOneWidget);
    final feed = await tester.runAsync(postRepository.homeFeed);
    expect(feed!.first.caption, caption);
    expect(feed.first.snapshotSessionId, isNull);
  }

  testWidgets('without the posts_snapshot capability the snapshot toggle '
      'is absent and the post carries no snapshot (store build)', (
    tester,
  ) async {
    // The report api/common answers today: no posts_snapshot key.
    await expectNoSnapshot(tester, capabilitiesAre(Capabilities.all));
  });

  testWidgets('without a profile name the alt text is left to the server, '
      'never "Outfit by " with no name', (tester) async {
    final postRepository = PostRepositoryFake(uploadDelay: Duration.zero);
    await bootToComposer(
      tester,
      postRepository: postRepository,
      profileRepository: _NoProfile(),
    );
    await addPhotosAndCaption(tester);
    await tester.tap(topBarAction('Post'));
    await tester.pumpAndSettle();

    final feed = await tester.runAsync(postRepository.homeFeed);
    expect(feed!.first.caption, caption);
    expect(feed.first.media.map((m) => m.altText).toSet(), <String>{''});
  });

  testWidgets('the snapshot toggle appears once the server reports '
      'posts_snapshot, and the post carries its value', (tester) async {
    final postRepository = PostRepositoryFake(uploadDelay: Duration.zero);
    final measurementRepository = MeasurementRepositoryFake();
    await bootToComposer(
      tester,
      postRepository: postRepository,
      measurementRepository: measurementRepository,
      overrides: <Override>[
        capabilitiesAre(const Capabilities(postsSnapshot: true)),
      ],
    );
    final newestSessionId = await tester.runAsync(() async {
      final sessions = await measurementRepository.vaultSessions();
      return sessions.first.id;
    });

    expect(find.text('Attach Measurement Snapshot'), findsOneWidget);
    await addPhotosAndCaption(tester);
    await tester.tap(topBarAction('Post'));
    await tester.pumpAndSettle();

    final feed = await tester.runAsync(postRepository.homeFeed);
    expect(feed!.first.snapshotSessionId, newestSessionId);
  });

  testWidgets('tapping the snapshot card flips the switch', (tester) async {
    await bootToComposer(tester);

    await tester.tap(find.text('Attach Measurement Snapshot'));
    await tester.pump();
    expect(tester.widget<AppSwitch>(find.byType(AppSwitch)).value, isFalse);

    await tester.tap(find.byType(AppSwitch));
    await tester.pump();
    expect(tester.widget<AppSwitch>(find.byType(AppSwitch)).value, isTrue);
  });
}

/// A gate whose refusal names no photo (`details.index` missing).
class _UnindexedRefusal extends PostRepositoryFake {
  _UnindexedRefusal(this.refusal) : super(uploadDelay: Duration.zero);

  final MediaRefusal refusal;

  @override
  Future<Post> createPost({
    required String caption,
    required List<PostMedia> media,
    String? snapshotSessionId,
    List<String> styleTags = const <String>[],
    double? garmentLengthCm,
  }) async => throw MediaRefusedException(index: null, refusal: refusal);
}

/// A profile read that returns nothing.
class _NoProfile extends ProfileRepositoryFake {
  @override
  Future<Profile?> me() async => null;
}
