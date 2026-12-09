import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/feed/presentation/composer_screen.dart';
import 'package:apparule/src/features/measurements/presentation/capture_screen.dart';
import 'package:apparule/src/features/measurements/presentation/capture_view_model.dart';
import 'package:apparule/src/features/reels/presentation/reel_creator_state.dart';
import 'package:apparule/src/features/reels/presentation/reel_details_screen.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart' show WidgetTester;
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/golden_themes.dart';
import '../../helpers/in_memory_persistence.dart';
import '../../helpers/screen_frame.dart';

/// Pins Capture to one step, as the phone goldens do.
class _FixedCaptureViewModel extends CaptureViewModel {
  _FixedCaptureViewModel(this.fixed);

  final CaptureState fixed;

  @override
  CaptureState build() => fixed;
}

/// A recorded Reel: Details opens on one; without it, it goes back to the
/// camera.
class _RecordedDraft extends ReelDraftNotifier {
  @override
  ReelDraft build() => const ReelDraft(
    poster: 'assets/seed/dev/social/looks/ifeoma-studio-day.jpg',
  );
}

final List<Override> _recorded = <Override>[
  reelDraftProvider.overrideWith(_RecordedDraft.new),
];

/// The iPad mini in portrait and in landscape.
const Size _portrait = Size(744, 1133);
const Size _landscape = Size(1133, 744);

/// One capture or creation page on the iPad (C84): the whole window in
/// portrait and in landscape; both themes.
void _ipadGolden(
  String name,
  String fileName,
  Widget screen, {
  List<Override> overrides = const <Override>[],
  Future<void> Function(WidgetTester tester)? pump,
  ViewerPersona? viewerPersona,
}) {
  GoldenTestScenario scenario(String label, Size size) => GoldenTestScenario(
    name: label,
    child: viewerPersona == null
        ? screenFrame(screen, size: size, overrides: overrides)
        : _personaFrame(
            screen,
            size: size,
            viewerPersona: viewerPersona,
            overrides: overrides,
          ),
  );
  themedGoldenTest(
    name,
    fileName: fileName,
    pumpBeforeTest: pump ?? precacheThenFrame,
    builder: () => GoldenTestGroup(
      columns: 2,
      children: <GoldenTestScenario>[
        scenario('iPad portrait', _portrait),
        scenario('iPad landscape', _landscape),
      ],
    ),
  );
}

void main() {
  // The height step reads the saved unit through the persistence seam.
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues(<String, Object>{});

  _ipadGolden(
    'CaptureScreen viewfinder iPad',
    'ipad_capture_camera',
    const CaptureScreen(),
    overrides: <Override>[
      captureViewModelProvider.overrideWith(
        () => _FixedCaptureViewModel(
          const CaptureState(heightCm: 168, cameraReady: true),
        ),
      ),
    ],
  );
  _ipadGolden(
    'CaptureScreen height iPad',
    'ipad_capture_height',
    const CaptureScreen(),
    overrides: <Override>[
      captureViewModelProvider.overrideWith(
        () => _FixedCaptureViewModel(
          const CaptureState(step: CaptureStep.height, heightCm: 170),
        ),
      ),
    ],
  );
  _ipadGolden(
    'ComposerScreen iPad',
    'ipad_composer_screen',
    const ComposerScreen(
      initialMedia: <PickedMedia>[
        PickedMedia(
          url: '/social/looks/adaora-lace-aso-ebi.jpg',
          sizeBytes: 512 * 1024,
          mimeType: 'image/jpeg',
        ),
        PickedMedia(
          url: '/social/looks/iyabo-agbada-royal.jpg',
          sizeBytes: 512 * 1024,
          mimeType: 'image/jpeg',
        ),
        PickedMedia(
          url: '/social/looks/aisha-linen-kaftan.jpg',
          sizeBytes: 512 * 1024,
          mimeType: 'image/jpeg',
        ),
      ],
      initialCaption:
          'Agbada set — brocade, relaxed fit, made to your measurements.',
    ),
  );
  _ipadGolden(
    'ReelDetailsScreen iPad',
    'ipad_reel_details_screen',
    const ReelDetailsScreen(),
    viewerPersona: ViewerPersona.designer,
    overrides: _recorded,
    pump: settleThenPrecache,
  );
  _ipadGolden(
    'ReelDetailsScreen designer gate iPad',
    'ipad_reel_details_gate',
    const ReelDetailsScreen(),
    overrides: _recorded,
    pump: settleThenPrecache,
  );
}

/// [screenFrame] for a viewer persona (a designer): the fake provider set
/// built for that persona, so the persona is not overridden twice.
Widget _personaFrame(
  Widget screen, {
  required Size size,
  required ViewerPersona viewerPersona,
  List<Override> overrides = const <Override>[],
}) => ProviderScope(
  overrides: <Override>[
    ...fakeRepositoryOverrides(
      persistenceService: InMemoryPersistenceService(),
      viewerPersona: viewerPersona,
    ),
    ...overrides,
  ],
  child: Localizations(
    locale: const Locale('en'),
    delegates: appLocalizationsDelegates,
    child: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(size: size),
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
