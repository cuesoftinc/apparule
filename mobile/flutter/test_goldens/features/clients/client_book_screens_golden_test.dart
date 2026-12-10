import 'dart:async';

import 'package:alchemist/alchemist.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/features/clients/data/client_book_repository.dart';
import 'package:apparule/src/features/clients/data/client_book_repository_fake.dart';
import 'package:apparule/src/features/clients/presentation/client_book_screen.dart';
import 'package:apparule/src/features/clients/presentation/client_screen.dart';
import 'package:apparule/src/features/clients/presentation/measurement_sharing_screen.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter/widgets.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/golden_themes.dart';
import '../../helpers/screen_frame.dart';

/// C16 client book, C17 client and C18 measurement sharing (R21, R5): the
/// designer's book with its sort, search and chips, one client typed by hand,
/// one linked to an Apparule account with orders, one not yet measured, the
/// empty book and the non-designer, and the client's own sharing page, both
/// themes.
void main() {
  final pinned = DateTime.utc(2026, 7, 22, 12);

  const designer = SignedInViewer(
    id: 'acct-amara',
    username: 'amara.designs',
    displayName: 'Amara',
    isDesigner: true,
    isAdult: true,
  );
  const shopper = SignedInViewer(
    id: 'acct-kiki',
    username: 'kiki.adeyemi',
    displayName: 'Kiki',
    isAdult: true,
  );

  List<Override> framed(ClientBookRepository book, SignedInViewer viewer) =>
      <Override>[
        clockProvider.overrideWith(
          (ref) =>
              () => pinned,
        ),
        clientBookRepositoryProvider.overrideWith((ref) => book),
        signedInViewerProvider.overrideWith((ref) async => viewer),
      ];

  GoldenTestScenario book(
    String name,
    ClientBookRepository repository,
    SignedInViewer viewer,
  ) => GoldenTestScenario(
    name: name,
    child: screenFrame(
      const ClientBookScreen(),
      overrides: framed(repository, viewer),
    ),
  );

  GoldenTestScenario client(String name, String search) {
    final repository = ClientBookRepositoryFake(now: pinned);
    return GoldenTestScenario(
      name: name,
      child: screenFrame(
        _ClientFor(book: repository, search: search),
        overrides: framed(repository, designer),
      ),
    );
  }

  themedGoldenTest(
    'ClientBookScreen',
    fileName: 'client_book_screen',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        book('seeded book', ClientBookRepositoryFake(now: pinned), designer),
        book(
          'empty book',
          ClientBookRepositoryFake(now: pinned, seed: false),
          designer,
        ),
        book('not a designer', ClientBookRepositoryFake(now: pinned), shopper),
      ],
    ),
  );

  themedGoldenTest(
    'ClientScreen',
    fileName: 'client_screen',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        client('typed by hand (Zainab)', 'Zainab'),
        client('linked account with an order (Kiki)', 'Kiki'),
        client('not measured yet (Dayo)', 'Dayo'),
      ],
    ),
  );

  themedGoldenTest(
    'MeasurementSharingScreen',
    fileName: 'measurement_sharing_screen',
    pumpBeforeTest: settleThenPrecache,
    builder: () => GoldenTestGroup(
      columns: 1,
      children: <GoldenTestScenario>[
        GoldenTestScenario(
          name: 'a request, a share and the designer field',
          child: screenFrame(
            const MeasurementSharingScreen(),
            overrides: framed(ClientBookRepositoryFake(now: pinned), shopper),
          ),
        ),
      ],
    ),
  );
}

/// Opens the client the book's search finds first: the fake mints its ids in
/// seeding order, so the golden asks for one by name instead of hard-coding it.
class _ClientFor extends StatefulWidget {
  const _ClientFor({required this.book, required this.search});

  final ClientBookRepository book;
  final String search;

  @override
  State<_ClientFor> createState() => _ClientForState();
}

class _ClientForState extends State<_ClientFor> {
  String? _id;

  @override
  void initState() {
    super.initState();
    unawaited(
      widget.book.clients(query: widget.search).then((found) {
        if (mounted) setState(() => _id = found.single.id);
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final id = _id;
    return id == null ? const SizedBox.shrink() : ClientScreen(clientId: id);
  }
}
