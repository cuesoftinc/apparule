import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/sample/sample_clock.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/live_events/presentation/live_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/in_memory_persistence.dart';

/// A screen of the family in a window of [size], on the fake data at the
/// sample clock, as a shopper or a designer.
Widget liveFrame(Widget screen, Size size, {bool designer = false}) =>
    ProviderScope(
      overrides: <Override>[
        ...fakeRepositoryOverrides(
          authRepository: AuthRepositoryFake(
            initialSession: AuthRepositoryFake.seedSession,
          ),
          persistenceService: InMemoryPersistenceService(),
          viewerPersona: designer
              ? ViewerPersona.designer
              : ViewerPersona.shopper,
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
                child: screen,
              ),
            ),
          ),
        ),
      ),
    );
