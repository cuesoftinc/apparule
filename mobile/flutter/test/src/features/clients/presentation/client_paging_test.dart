import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/clients/data/client_book_repository_fake.dart';
import 'package:apparule/src/features/clients/domain/client_book.dart';
import 'package:apparule/src/features/clients/presentation/client_book_screen.dart';
import 'package:apparule/src/features/clients/presentation/measurement_sharing_screen.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter/material.dart' show CustomScrollView, Size, Widget;
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/paged_list_harness.dart';
import '../../../../helpers/pump_app.dart';

const SignedInViewer _designer = SignedInViewer(
  id: 'acct-amara',
  username: 'amara.designs',
  displayName: 'Amara',
  isDesigner: true,
  isAdult: true,
);

const SignedInViewer _shopper = SignedInViewer(
  id: 'acct-kiki',
  username: 'kiki.adeyemi',
  displayName: 'Kiki',
  isAdult: true,
);

/// A book of 45 clients and 45 shares, served 20 at a time.
class _Book extends ClientBookRepositoryFake {
  _Book(this.source) : super(seed: false);

  final PagedSource source;

  @override
  Future<PagedPage<Client>> clientsPage({
    String query = '',
    ClientSort sort = ClientSort.name,
    String? cursor,
  }) => source.serve(<Client>[
    for (var i = 0; i < 45; i++)
      Client(
        id: 'c$i',
        name: 'Client $i',
        contact: '',
        notes: '',
        template: null,
        shared: false,
        share: null,
        measuredAt: null,
        sessionCount: 0,
        orderCount: 0,
        createdAt: DateTime.utc(2026),
      ),
  ], cursor);

  @override
  Future<PagedPage<MeasurementShare>> mySharesPage({String? cursor}) =>
      source.serve(<MeasurementShare>[
        for (var i = 0; i < 45; i++)
          MeasurementShare(
            id: 's$i',
            status: ShareStatus.active,
            requestedByDesigner: false,
            username: 'designer$i',
            displayName: 'Designer $i',
          ),
      ], cursor);
}

void main() {
  Future<void> open(
    WidgetTester tester,
    PagedSource source,
    Widget screen,
    SignedInViewer viewer,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpApp(
      screen,
      signedInViewer: viewer,
      clientBookRepository: _Book(source),
      reducedMotion: true,
    );
    await settle(tester);
  }

  pagedListTests(
    list: 'the client book',
    newSource: PagedSource.new,
    rowText: (i) => 'Client $i',
    scrollable: find.byType(CustomScrollView),
    open: (tester, source) =>
        open(tester, source, const ClientBookScreen(), _designer),
  );

  pagedListTests(
    list: 'the measurement shares',
    newSource: PagedSource.new,
    rowText: (i) => 'Designer $i',
    open: (tester, source) =>
        open(tester, source, const MeasurementSharingScreen(), _shopper),
  );
}
