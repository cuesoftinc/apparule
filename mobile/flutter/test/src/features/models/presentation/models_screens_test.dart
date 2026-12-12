import 'dart:async';

import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/ui/skeleton.dart' show SkeletonFill;
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/features/models/data/models_repository.dart';
import 'package:apparule/src/features/models/data/models_repository_fake.dart';
import 'package:apparule/src/features/models/domain/model_models.dart';
import 'package:apparule/src/features/models/presentation/booking_sheet.dart';
import 'package:apparule/src/features/models/presentation/bookings_screen.dart';
import 'package:apparule/src/features/models/presentation/model_editor_screen.dart';
import 'package:apparule/src/features/models/presentation/model_profile_screen.dart';
import 'package:apparule/src/features/models/presentation/model_tile.dart';
import 'package:apparule/src/features/models/presentation/models_screen.dart';
import 'package:apparule/src/features/profile/data/roles_repository.dart'
    show modelRole;
import 'package:apparule/src/features/profile/data/roles_repository_fake.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/pump_app.dart';

/// Models on a phone and on the iPad: the discovery grid, the portfolio
/// profile, the booking request and the bookings inbox, each in the one 3:4
/// tile shape, with loading layouts that match what they load (R34, R35).
final DateTime _today = DateTime(2026, 12, 9);

const Size _phone = Size(393, 1800);
const Size _ipadPortrait = Size(744, 1800);
const Size _ipadLandscape = Size(1024, 1800);

const SignedInViewer _designer = SignedInViewer(
  id: 'maisonadaora',
  username: 'maisonadaora',
  displayName: 'Maison Adaora',
  isDesigner: true,
  isAdult: true,
);

const SignedInViewer _shopper = SignedInViewer(
  id: 'temi.adeyemi',
  username: 'temi.adeyemi',
  displayName: 'Temitope Adeyemi',
  isAdult: true,
);

ModelsRepositoryFake _repo({
  String viewer = 'maisonadaora',
  bool canBook = true,
}) => ModelsRepositoryFake(
  viewer: viewer,
  canBook: () => canBook,
  now: () => _today,
);

/// Holds the discovery list until [gate] completes.
class _GatedModels extends ModelsRepositoryFake {
  _GatedModels(this.gate) : super(viewer: 'maisonadaora', now: () => _today);

  final Completer<void> gate;

  @override
  Future<List<ModelSummary>> models({String? city, String? query}) async {
    await gate.future;
    return super.models(city: city, query: query);
  }

  @override
  Future<ModelProfile> model(String username) async {
    await gate.future;
    return super.model(username);
  }

  @override
  Future<PagedPage<ModelBooking>> bookingsPage(
    BookingSide side, {
    BookingState? state,
    String? cursor,
  }) async {
    await gate.future;
    return super.bookingsPage(side, state: state, cursor: cursor);
  }
}

Future<void> _pump(
  WidgetTester tester,
  Widget screen,
  ModelsRepository repository, {
  Size size = _phone,
  SignedInViewer viewer = _designer,
  Set<String> roles = const <String>{},
  bool settle = true,
}) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(const SizedBox());
  await tester.pumpApp(
    screen,
    reducedMotion: true,
    signedInViewer: viewer,
    modelsRepository: repository,
    rolesRepository: RolesRepositoryFake(roles: roles),
    overrides: <Override>[
      clockProvider.overrideWith(
        (ref) =>
            () => _today,
      ),
    ],
  );
  if (settle) await tester.pumpAndSettle();
}

List<Rect> _rects(WidgetTester tester, Finder finder) {
  final rects =
      <Rect>[
        for (var i = 0; i < finder.evaluate().length; i++)
          tester.getRect(finder.at(i)),
      ]..sort(
        (a, b) =>
            a.top == b.top ? a.left.compareTo(b.left) : a.top.compareTo(b.top),
      );
  return rects;
}

void main() {
  group('Models grid', () {
    for (final (size, columns) in <(Size, int)>[
      (_phone, 3),
      (_ipadPortrait, 4),
      (_ipadLandscape, 6),
    ]) {
      testWidgets('keeps 3:4 tiles at ${size.width.toInt()} wide', (
        tester,
      ) async {
        await _pump(tester, const ModelsScreen(), _repo(), size: size);

        final tiles = _rects(tester, find.byType(ModelTile));
        expect(tiles, hasLength(6));
        for (final tile in tiles) {
          expect(tile.width / tile.height, closeTo(0.75, 0.01));
        }
        final firstRow = tiles.where((t) => t.top == tiles.first.top);
        expect(firstRow.length, columns);
        expect(find.text('Junior Teen'), findsNothing);
        expect(find.text('Not booking'), findsOneWidget);
      });
    }

    testWidgets('searches by name and city and names an empty result', (
      tester,
    ) async {
      await _pump(tester, const ModelsScreen(), _repo());

      await tester.enterText(find.byType(TextField), 'lyon');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.byType(ModelTile), findsOneWidget);
      expect(find.text('Inès Benali'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'zzzz');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.byType(ModelTile), findsNothing);
      expect(find.text('No models match'), findsOneWidget);
    });

    for (final size in <Size>[_phone, _ipadPortrait, _ipadLandscape]) {
      testWidgets('its loading tiles match the loaded ones at '
          '${size.width.toInt()}', (tester) async {
        final gate = Completer<void>();
        await _pump(
          tester,
          const ModelsScreen(),
          _GatedModels(gate),
          size: size,
          settle: false,
        );
        await tester.pump(const Duration(milliseconds: 100));
        final loading = _rects(
          tester,
          find.descendant(
            of: find.byType(ModelTiles),
            matching: find.byType(SkeletonFill),
          ),
        );
        expect(loading, isNotEmpty);
        expect(find.byType(ModelTile), findsNothing);

        gate.complete();
        await tester.pumpAndSettle();
        final loaded = _rects(tester, find.byType(ModelTile));

        for (var i = 0; i < loaded.length; i++) {
          expect(loading[i].left, closeTo(loaded[i].left, 1), reason: 'x $i');
          expect(loading[i].top, closeTo(loaded[i].top, 1), reason: 'y $i');
          expect(loading[i].width, closeTo(loaded[i].width, 1));
          expect(loading[i].height, closeTo(loaded[i].height, 1));
        }
      });
    }
  });

  group('Model profile', () {
    for (final size in <Size>[_phone, _ipadPortrait]) {
      testWidgets('shows the portfolio and Book for a designer at '
          '${size.width.toInt()}', (tester) async {
        await _pump(
          tester,
          const ModelProfileScreen(username: 'ines.benali'),
          _repo(),
          size: size,
        );

        expect(find.text('Inès Benali'), findsOneWidget);
        expect(find.text('Runway and editorial'), findsOneWidget);
        expect(find.text('178 cm'), findsOneWidget);
        expect(find.text('Walks'), findsOneWidget);
        expect(find.text('Shoots'), findsOneWidget);
        expect(find.text('Sizes'), findsOneWidget);
        expect(find.text('Book'), findsOneWidget);
        // Four portfolio tiles and the one tagged look.
        final tiles = _rects(tester, find.byType(ModelTile));
        expect(tiles, hasLength(5));
        for (final tile in tiles) {
          expect(tile.width / tile.height, closeTo(0.75, 0.01));
        }
      });
    }

    testWidgets('its stats wrap instead of overflowing at double text', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await _pump(
        tester,
        const ModelProfileScreen(username: 'ines.benali'),
        _repo(),
        size: const Size(320, 700),
      );

      // At 2.5 times the text the stats stand below the list's built range.
      await tester.scrollUntilVisible(
        find.text('Walks'),
        200,
        scrollable: find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axis == Axis.vertical,
            )
            .first,
      );
      expect(find.text('Walks'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a shopper sees no Book button', (tester) async {
      await _pump(
        tester,
        const ModelProfileScreen(username: 'ines.benali'),
        _repo(canBook: false),
        viewer: _shopper,
      );

      expect(find.text('Book'), findsNothing);
    });

    testWidgets('a model not taking bookings says so', (tester) async {
      await _pump(
        tester,
        const ModelProfileScreen(username: 'amani.said'),
        _repo(),
      );

      expect(find.text('Book'), findsNothing);
      expect(find.text('Not taking bookings right now.'), findsOneWidget);
    });

    testWidgets('an account under 18 has no profile', (tester) async {
      await _pump(
        tester,
        const ModelProfileScreen(username: 'junior.teen'),
        _repo(),
      );

      expect(find.text('Junior Teen'), findsNothing);
      expect(find.text('Couldn’t load this model'), findsOneWidget);
    });

    testWidgets('its loading layout keeps the 3:4 tiles of the loaded one', (
      tester,
    ) async {
      final gate = Completer<void>();
      await _pump(
        tester,
        const ModelProfileScreen(username: 'ines.benali'),
        _GatedModels(gate),
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 100));
      final loading = _rects(
        tester,
        find.descendant(
          of: find.byType(ModelTiles),
          matching: find.byType(SkeletonFill),
        ),
      );
      expect(loading, isNotEmpty);

      gate.complete();
      await tester.pumpAndSettle();
      final loaded = _rects(tester, find.byType(ModelTile));

      expect(loading.first.width, closeTo(loaded.first.width, 1));
      expect(loading.first.height, closeTo(loaded.first.height, 1));
      expect(loading.first.left, closeTo(loaded.first.left, 1));
    });
  });

  group('Booking request', () {
    Future<void> openSheet(WidgetTester tester, ModelsRepository repo) async {
      await _pump(
        tester,
        const ModelProfileScreen(username: 'ines.benali'),
        repo,
      );
      await tester.tap(find.text('Book'));
      await tester.pumpAndSettle();
    }

    Future<void> pickFrom(WidgetTester tester, String label) async {
      await tester.tap(find.text('Pick a date').first);
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel(label));
      await tester.pump();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
    }

    testWidgets('sends a request for the picked day', (tester) async {
      final repo = _repo();
      await openSheet(tester, repo);
      expect(find.text('Book Inès Benali'), findsOneWidget);

      await pickFrom(tester, 'December 15, 2026');
      await tester.enterText(find.byType(TextField).first, 'Lookbook day');
      await tester.tap(find.text('Send Request'));
      await tester.pumpAndSettle();

      expect(find.text('Book Inès Benali'), findsNothing);
      final sent = (await repo.bookingsPage(
        BookingSide.requester,
      )).items.firstWhere((b) => b.startsOn == DateTime(2026, 12, 15));
      expect(sent.state, BookingState.pending);
      expect(sent.note, 'Lookbook day');
    });

    testWidgets('a start date is required', (tester) async {
      await openSheet(tester, _repo());

      await tester.tap(find.text('Send Request'));
      await tester.pumpAndSettle();

      expect(find.text('Pick a start date.'), findsOneWidget);
    });

    testWidgets('an accepted booking over the day says date taken', (
      tester,
    ) async {
      final repo = _repo();
      await openSheet(tester, repo);

      // The seeded accepted booking starts 20 days from today.
      await pickFrom(tester, 'December 29, 2026');
      await tester.tap(find.text('Send Request'));
      await tester.pumpAndSettle();

      expect(
        find.text('That model is booked on those days. Pick other dates.'),
        findsOneWidget,
      );
      expect(find.byType(BookingForm), findsOneWidget);
    });
  });

  group('Bookings inbox', () {
    testWidgets('the model accepts and declines pending requests', (
      tester,
    ) async {
      await _pump(
        tester,
        const BookingsScreen(),
        _repo(viewer: 'ines.benali'),
        viewer: _shopper,
        roles: <String>{modelRole},
      );

      expect(find.text('Received'), findsOneWidget);
      expect(find.text('Accept'), findsNWidgets(3));
      expect(find.text('Accepted'), findsOneWidget);

      // The third request is free of the accepted booking.
      await tester.tap(find.text('Accept').at(1));
      await tester.pumpAndSettle();
      expect(find.text('Accepted'), findsNWidgets(2));
      expect(find.text('Accept'), findsNWidgets(2));

      await tester.tap(find.text('Decline').last);
      await tester.pumpAndSettle();
      expect(find.text('Declined'), findsOneWidget);
    });

    testWidgets('accepting over a taken day says so and changes nothing', (
      tester,
    ) async {
      await _pump(
        tester,
        const BookingsScreen(),
        _repo(viewer: 'ines.benali'),
        viewer: _shopper,
        roles: <String>{modelRole},
      );

      await tester.tap(find.text('Accept').first);
      await tester.pumpAndSettle();

      expect(
        find.text('That model is booked on those days. Pick other dates.'),
        findsOneWidget,
      );
      expect(find.text('Accepted'), findsOneWidget);
    });

    testWidgets('the requester cancels', (tester) async {
      await _pump(tester, const BookingsScreen(), _repo());

      expect(find.text('Received'), findsNothing);
      expect(find.text('Cancel Booking'), findsNWidgets(3));
      await tester.tap(find.text('Cancel Booking').last);
      await tester.pumpAndSettle();
      expect(find.text('Cancelled'), findsOneWidget);
    });

    testWidgets('its loading cards match the loaded cards', (tester) async {
      final gate = Completer<void>();
      await _pump(
        tester,
        const BookingsScreen(),
        _GatedModels(gate),
        settle: false,
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(BookingsSkeleton), findsOneWidget);
      final loadingWidth = tester.getSize(find.byType(BookingsSkeleton)).width;

      gate.complete();
      await tester.pumpAndSettle();
      final card = tester.getSize(find.byType(BookingCard).first);

      expect(card.width, closeTo(loadingWidth - 32, 1));
    });

    testWidgets('an empty inbox is named', (tester) async {
      await _pump(
        tester,
        const BookingsScreen(),
        _repo(viewer: 'fatou.ndiaye'),
        viewer: _shopper,
      );

      expect(find.text('No bookings yet'), findsOneWidget);
    });
  });

  group('Model editor', () {
    testWidgets('saves the profile and adds and removes a portfolio item', (
      tester,
    ) async {
      final repo = _repo(viewer: 'chinedu.ok');
      await _pump(
        tester,
        const ModelEditorScreen(),
        repo,
        viewer: _shopper,
      );

      await tester.enterText(find.byType(TextField).at(0), 'Streetwear');
      await tester.enterText(find.byType(TextField).at(3), '181');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      final saved = await repo.myProfile();
      expect(saved.headline, 'Streetwear');
      expect(saved.heightCm, 181);

      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Gala walk');
      await tester.tap(find.text('Pick a date'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Confirm'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add').last);
      await tester.pumpAndSettle();

      expect((await repo.myProfile()).portfolio.single.title, 'Gala walk');
      expect(find.byType(ModelTile), findsOneWidget);
    });

    testWidgets('a height outside 120 to 230 cm is refused', (tester) async {
      final repo = _repo(viewer: 'chinedu.ok');
      await _pump(
        tester,
        const ModelEditorScreen(),
        repo,
        viewer: _shopper,
      );

      await tester.enterText(find.byType(TextField).at(3), '300');
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();

      expect(find.text('Height is between 120 and 230 cm.'), findsOneWidget);
      expect((await repo.myProfile()).heightCm, isNull);
    });
  });
}
