import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/models/data/models_repository_fake.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';
import 'package:apparule/src/features/models/presentation/bookings_screen.dart';
import 'package:apparule/src/features/models/presentation/models_screen.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/paged_list_checks.dart';
import '../../../../helpers/pump_app.dart';

const SignedInViewer _shopper = SignedInViewer(
  id: 'temi.adeyemi',
  username: 'temi.adeyemi',
  displayName: 'Temitope Adeyemi',
  isAdult: true,
);

ModelRef _person(String name) =>
    ModelRef(id: 'acc-$name', username: name, displayName: name);

/// 45 models and 45 bookings in pages of 20, every page read recorded.
class _Paged extends ModelsRepositoryFake {
  _Paged(this.probe);

  final PageProbe probe;

  @override
  Future<PagedPage<ModelSummary>> modelsPage({
    String? city,
    String? query,
    String? cursor,
  }) async {
    probe.read(cursor);
    return pageOfList(<ModelSummary>[
      for (var i = 0; i < 45; i++)
        ModelSummary(
          person: _person('Model $i'),
          headline: 'Runway',
          city: 'Lagos',
        ),
    ], cursor);
  }

  @override
  Future<PagedPage<ModelBooking>> bookingsPage(
    BookingSide side, {
    BookingState? state,
    String? cursor,
  }) async {
    probe.read(cursor);
    return pageOfList(<ModelBooking>[
      for (var i = 0; i < 45; i++)
        ModelBooking(
          id: 'b$i',
          state: BookingState.pending,
          startsOn: DateTime(2027, 1, 10),
          endsOn: DateTime(2027, 1, 10),
          model: _person('Model $i'),
          requester: _person('Requester $i'),
        ),
    ], cursor);
  }
}

Future<PageProbe> _open(WidgetTester tester, Widget screen) async {
  final probe = PageProbe();
  tester.view
    ..physicalSize = const Size(393, 700)
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpApp(
    screen,
    reducedMotion: true,
    modelsRepository: _Paged(probe),
    signedInViewer: _shopper,
  );
  await tester.pumpAndSettle();
  return probe;
}

void main() {
  pagedListTests(
    'Models',
    open: (tester) => _open(tester, const ModelsScreen()),
    row: (i) => 'Model $i',
  );

  pagedListTests(
    'Bookings',
    open: (tester) => _open(tester, const BookingsScreen()),
    row: (i) => 'Model $i',
  );
}
