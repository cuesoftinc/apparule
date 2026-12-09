import 'dart:async';

import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/sample/sample_clock.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/live_events/data/live_repository_fake.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/adaptive_golden.dart';
import '../../helpers/in_memory_persistence.dart';

/// A screen of the family in a window of [size], on the fake data at the
/// sample clock, as a shopper or a designer.
///
/// The earnings record that says whether the viewer hosts is read at once,
/// so a designer's goldens draw the form rather than the page before it
/// knows. [eventRepository] and [liveRepository] swap in a load that never
/// lands, for the Loading goldens.
Widget liveFrame(
  Widget screen,
  Size size, {
  String path = '/runways',
  bool designer = false,
  EventRepository? eventRepository,
  LiveRepository? liveRepository,
}) {
  final persona = designer ? ViewerPersona.designer : ViewerPersona.shopper;
  return ProviderScope(
    overrides: <Override>[
      ...fakeRepositoryOverrides(
        authRepository: AuthRepositoryFake(
          initialSession: AuthRepositoryFake.seedSession,
        ),
        persistenceService: InMemoryPersistenceService(),
        viewerPersona: persona,
        earningsRepository: EarningsRepositoryFake(
          viewer: persona.username,
          resolveDelay: Duration.zero,
        ),
        eventRepository: eventRepository,
        liveRepository: liveRepository,
      ),
      clockProvider.overrideWith(
        (ref) =>
            () => sampleNow,
      ),
      liveRoomPollProvider.overrideWithValue(Duration.zero),
    ],
    child: Localizations(
      locale: const Locale('en'),
      delegates: appLocalizationsDelegates,
      child: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            size: size,
            disableAnimations: true,
          ),
          child: WindowInfo(
            size: size,
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: adaptiveFrame(screen, size, path: path),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Events and fashion weeks that never land: the Loading layouts.
class LoadingEvents extends EventRepositoryFake {
  @override
  Future<List<Event>> events({String? fashionWeekId}) =>
      Completer<List<Event>>().future;

  @override
  Future<List<FashionWeek>> fashionWeeks() =>
      Completer<List<FashionWeek>>().future;
}

/// Streams that never land.
class LoadingLive extends LiveRepositoryFake {
  @override
  Future<List<LiveStream>> liveNow() => Completer<List<LiveStream>>().future;
}

/// A few frames while a load never lands: the skeleton as it stands.
Future<void> pumpLoading(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
