import 'package:apparule/src/core/data/api_json.dart' show AccountRef;
import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/press/data/press_repository_fake.dart';
import 'package:apparule/src/features/press/domain/press_models.dart';
import 'package:apparule/src/features/press/presentation/event_press_screen.dart';
import 'package:apparule/src/features/press/presentation/press_replays_screen.dart';
import 'package:apparule/src/features/press/presentation/press_screen.dart';
import 'package:apparule/src/features/press/presentation/staff_verifications_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../helpers/capabilities_override.dart';
import '../../../helpers/paged_list_checks.dart';
import '../../../helpers/pump_app.dart';

/// 45 of every press list, in pages of 20, every page read recorded.
class _Press extends PressRepositoryFake {
  _Press(this.probe)
    : super(profile: const PressProfile(outlet: 'Lagos Weekly'));

  final PageProbe probe;

  @override
  Future<PagedPage<Accreditation>> myAccreditationsPage({
    String? cursor,
  }) async {
    probe.read(cursor);
    return pageOfList(_passes(), cursor);
  }

  @override
  Future<PagedPage<Accreditation>> eventAccreditationsPage(
    String eventId, {
    String? cursor,
  }) async {
    probe.read(cursor);
    return pageOfList(_passes(), cursor);
  }

  @override
  Future<PagedPage<PressReplay>> replaysPage({String? cursor}) async {
    probe.read(cursor);
    return pageOfList(<PressReplay>[
      for (var i = 0; i < 45; i++)
        PressReplay(id: 'r$i', caption: 'Replay $i', designerName: 'Zainab'),
    ], cursor);
  }

  @override
  Future<PagedPage<StaffVerification>> staffQueuePage({
    required VerificationKind kind,
    VerificationStatus state = VerificationStatus.pending,
    String? cursor,
  }) async {
    probe.read(cursor);
    return pageOfList(<StaffVerification>[
      for (var i = 0; i < 45; i++)
        StaffVerification(
          kind: kind,
          person: AccountRef(
            id: 'acc-$i',
            username: 'press$i',
            displayName: 'Press $i',
          ),
          name: 'Outlet $i',
          verification: const Verification(status: VerificationStatus.pending),
        ),
    ], cursor);
  }

  List<Accreditation> _passes() => <Accreditation>[
    for (var i = 0; i < 45; i++)
      Accreditation(
        id: 'a$i',
        eventId: 'e1',
        state: AccreditationState.requested,
        eventTitle: 'Show $i',
        pressName: 'Show $i',
      ),
  ];
}

Future<PageProbe> _open(
  WidgetTester tester,
  Widget screen, {
  double height = 700,
}) async {
  final probe = PageProbe();
  tester.view
    ..physicalSize = Size(393, height)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpApp(
    screen,
    pressRepository: _Press(probe),
    overrides: <Override>[capabilitiesAre(Capabilities.all)],
    reducedMotion: true,
  );
  await tester.pumpAndSettle();
  return probe;
}

void main() {
  pagedListTests(
    'Press replays',
    open: (tester) => _open(tester, const PressReplaysScreen()),
    row: (i) => 'Replay $i',
  );

  pagedListTests(
    'Event accreditations',
    open: (tester) => _open(tester, const EventPressScreen(eventId: 'e1')),
    row: (i) => 'Show $i · ',
  );

  pagedListTests(
    'My accreditations',
    open: (tester) => _open(tester, const PressScreen(), height: 1500),
    row: (i) => 'Show $i',
  );

  pagedListTests(
    'Staff verification queue',
    open: (tester) => _open(tester, const StaffVerificationsScreen()),
    row: (i) => 'Outlet $i',
  );
}
