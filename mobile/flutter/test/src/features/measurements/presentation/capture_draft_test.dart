import 'dart:convert';

import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/measurements/data/camera_service_fake.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository_fake.dart';
import 'package:apparule/src/features/measurements/domain/capture_photo.dart';
import 'package:apparule/src/features/measurements/domain/measurement_exception.dart';
import 'package:apparule/src/features/measurements/domain/measurement_session.dart';
import 'package:apparule/src/features/measurements/domain/measurement_template.dart';
import 'package:apparule/src/features/measurements/presentation/capture_screen.dart';
import 'package:apparule/src/features/measurements/presentation/capture_view_model.dart';
import 'package:apparule/src/features/measurements/presentation/manual_entry_screen.dart';
import 'package:apparule/src/features/measurements/presentation/measurements_view.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/widgets.dart' show Element, Scrollable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/in_memory_persistence.dart';

/// The capture draft (flows/vault.md §1): the photos the app took stay on the
/// phone, encrypted, until they are measured and the result is saved or
/// discarded. A lost connection or a killed app never loses them; the vault
/// offers "1 unsaved capture", which sends the same photos with the same
/// key; signing out drops them.
void main() {
  late InMemoryPersistenceService persistence;

  setUp(() => persistence = InMemoryPersistenceService());

  Future<void> boot(
    WidgetTester tester,
    MeasurementRepositoryFake repository,
  ) => pumpBootedApp(
    tester,
    reducedMotion: true,
    authRepository: AuthRepositoryFake(
      initialSession: AuthRepositoryFake.seedSession,
    ),
    persistenceService: persistence,
    cameraService: CameraServiceFake(),
    measurementRepository: repository,
    preferences: <String, Object>{'capture_guide_seen': true},
  );

  Future<void> openCapture(WidgetTester tester) async {
    routerOf(tester).go(const CaptureRoute().location);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> shoot(WidgetTester tester) async {
    await tester.tap(find.bySemanticsLabel('Take Photo'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('a lost connection keeps both photos; the vault offers them and '
      'they go again with the same key', (tester) async {
    final repository = _Flaky();
    await boot(tester, repository);
    await openCapture(tester);
    await shoot(tester);
    await shoot(tester);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();

    expect(find.text('Couldn’t upload your photos'), findsOneWidget);
    // The state's promise is what the code does: the photos are on the phone.
    expect(
      find.text(
        'Check your connection and try again. Your photos stay on this '
        'device, so you can send them again later.',
      ),
      findsOneWidget,
    );
    final draft = persistence.captureDraft;
    expect(draft.front, isNotNull);
    expect(draft.side, isNotNull);
    final meta = jsonDecode(draft.meta!) as Map<String, dynamic>;
    final key = meta['key'] as String?;
    expect(key, isNotNull);
    expect(repository.keys, <String?>[key]);

    // The app goes away; the vault offers the capture it kept.
    routerOf(tester).go(const VaultRoute().location);
    await tester.pumpAndSettle();
    // The vault's actions end the list, so the chip is scrolled into view.
    await tester.scrollUntilVisible(
      find.text('1 unsaved capture'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('1 unsaved capture'), findsOneWidget);

    await tester.tap(find.text('1 unsaved capture'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pump(const Duration(milliseconds: 800));
    await tester.pump();

    // Sent again without a retake: same photos, same key, now measured.
    expect(repository.keys, <String?>[key, key]);
    expect(repository.fronts.toSet(), hasLength(1));
    expect(find.byType(MeasurementsView), findsOneWidget);

    // Saved: nothing is left on the phone. Save ends the list.
    await tester.scrollUntilVisible(
      find.text('Save to Vault'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('Save to Vault'));
    await tester.pump();
    await tester.tap(find.text('Save to Vault'));
    await tester.pumpAndSettle();
    expect(persistence.captureDraft.meta, isNull);
    expect(persistence.captureDraft.front, isNull);
    expect(find.text('1 unsaved capture'), findsNothing);
  });

  testWidgets('a front photo alone resumes at Pose 2', (tester) async {
    await boot(tester, MeasurementRepositoryFake());
    persistence.captureDraft = (
      meta: jsonEncode(<String, Object?>{'v': 1}),
      front: base64Encode(<int>[1, 2, 3]),
      side: null,
    );
    await openCapture(tester);
    expect(find.text('Step 1 of 2 · Side Photo'), findsOneWidget);
    final state = tester.element(find.byType(CaptureScreen)).readCaptureState();
    expect(state.frontPhoto?.bytes, <int>[1, 2, 3]);
  });

  testWidgets('tape entry instead drops the draft', (tester) async {
    await boot(tester, _Flaky());
    await openCapture(tester);
    await shoot(tester);
    await shoot(tester);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
    expect(persistence.captureDraft.front, isNotNull);

    await tester.tap(find.text('Enter Manually Instead'));
    await tester.pumpAndSettle();
    expect(find.byType(ManualEntryScreen), findsOneWidget);
    expect(persistence.captureDraft.meta, isNull);
    expect(persistence.captureDraft.front, isNull);
  });

  testWidgets('signing out drops the draft with the token', (tester) async {
    await boot(tester, MeasurementRepositoryFake());
    persistence.captureDraft = (
      meta: jsonEncode(<String, Object?>{'v': 1}),
      front: base64Encode(<int>[1]),
      side: base64Encode(<int>[2]),
    );
    await persistence.clearSessionToken();
    expect(persistence.captureDraft.meta, isNull);
    expect(persistence.captureDraft.front, isNull);
    expect(persistence.captureDraft.side, isNull);
  });
}

extension on Element {
  CaptureState readCaptureState() =>
      ProviderScope.containerOf(this).read(captureViewModelProvider);
}

/// Answers the first capture as a lost connection, then measures; records
/// each send's key and front photo.
class _Flaky extends MeasurementRepositoryFake {
  _Flaky() : super(processingDelay: Duration.zero);

  final List<String?> keys = <String?>[];
  final List<String> fronts = <String>[];

  @override
  Future<MeasurementSession> submitCapture({
    required CapturePhoto front,
    required CapturePhoto side,
    required double userHeightCm,
    required MeasurementTemplate template,
    double? userWeightKg,
    void Function()? onSafetyCheckStarting,
    String? idempotencyKey,
  }) async {
    keys.add(idempotencyKey);
    fronts.add(base64Encode(front.bytes));
    if (keys.length == 1) {
      throw const CaptureUnavailableException('connectionError');
    }
    return super.submitCapture(
      front: front,
      side: side,
      userHeightCm: userHeightCm,
      userWeightKg: userWeightKg,
      template: template,
      idempotencyKey: idempotencyKey,
    );
  }
}
