import 'package:apparule/src/core/ui/empty_state.dart';
import 'package:apparule/src/core/ui/skeleton.dart';
import 'package:apparule/src/features/clients/data/client_book_repository.dart';
import 'package:apparule/src/features/clients/data/client_book_repository_fake.dart';
import 'package:apparule/src/features/clients/domain/client_book.dart';
import 'package:apparule/src/features/clients/presentation/client_book_screen.dart';
import 'package:apparule/src/features/clients/presentation/client_screen.dart';
import 'package:apparule/src/features/clients/presentation/client_widgets.dart';
import 'package:apparule/src/features/clients/presentation/measurement_sharing_screen.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/icon_action.dart';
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

/// A router the screens push into, so a tap on a row has somewhere to go.
Widget _routed(Widget screen) => InheritedGoRouter(
  goRouter: GoRouter(
    routes: <RouteBase>[GoRoute(path: '/', builder: (_, _) => screen)],
  ),
  child: screen,
);

void main() {
  group('the client book page', () {
    testWidgets('lists the clients with contact, measured date and orders', (
      tester,
    ) async {
      await tester.pumpApp(
        _routed(const ClientBookScreen()),
        signedInViewer: _designer,
        clientBookRepository: ClientBookRepositoryFake(),
      );
      await tester.pumpAndSettle();
      expect(find.byType(ClientRow), findsNWidgets(5));
      expect(find.text('Zainab Bello'), findsOneWidget);
      expect(find.text('+234 803 555 0142'), findsOneWidget);
      expect(find.text('No contact saved'), findsNWidgets(2));
      expect(find.text('Shared'), findsOneWidget);
      expect(find.text('1 order'), findsOneWidget);
    });

    testWidgets('searches by name and says when nothing matches', (
      tester,
    ) async {
      await tester.pumpApp(
        _routed(const ClientBookScreen()),
        signedInViewer: _designer,
        clientBookRepository: ClientBookRepositoryFake(),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(EditableText).first, 'zain');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.byType(ClientRow), findsOneWidget);
      await tester.enterText(find.byType(EditableText).first, 'zzzz');
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(find.text('No Clients Found'), findsOneWidget);
      await tester.tap(find.text('Clear Search'));
      await tester.pumpAndSettle();
      expect(find.byType(ClientRow), findsNWidgets(5));
    });

    testWidgets('sorts by last measured', (tester) async {
      await tester.pumpApp(
        _routed(const ClientBookScreen()),
        signedInViewer: _designer,
        clientBookRepository: ClientBookRepositoryFake(),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Last Measured'));
      await tester.pumpAndSettle();
      final first = tester
          .widgetList<ClientRow>(find.byType(ClientRow))
          .first
          .client
          .name;
      expect(first, 'Zainab Bello');
    });

    testWidgets('a shopper is told it is for designers', (tester) async {
      await tester.pumpApp(
        _routed(const ClientBookScreen()),
        signedInViewer: _shopper,
        clientBookRepository: ClientBookRepositoryFake(),
      );
      await tester.pumpAndSettle();
      expect(find.text('Designers Only'), findsOneWidget);
      expect(find.byType(ClientRow), findsNothing);
    });

    testWidgets('adding a client needs a name', (tester) async {
      final book = ClientBookRepositoryFake();
      await tester.pumpApp(
        _routed(const ClientBookScreen()),
        signedInViewer: _designer,
        clientBookRepository: book,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Client').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Add Client').last);
      await tester.pumpAndSettle();
      expect(find.text('Add the client’s name'), findsOneWidget);
      expect((await book.clientsPage()).items, hasLength(5));
    });
  });

  group('one client', () {
    Future<String> idOf(ClientBookRepository book, String name) async =>
        (await book.clientsPage(query: name)).items.single.id;

    testWidgets('a client that cannot be found shows the not-found state', (
      tester,
    ) async {
      await tester.pumpApp(
        _routed(const ClientScreen(clientId: 'nobody')),
        signedInViewer: _designer,
        clientBookRepository: ClientBookRepositoryFake(),
        reducedMotion: true,
      );
      await tester.pumpAndSettle();
      expect(find.byType(NotFoundState), findsOneWidget);
      expect(find.text('This client isn’t available'), findsOneWidget);
      expect(find.text('Back to Clients'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
    });

    testWidgets('shows their measurements and the Swaves actions', (
      tester,
    ) async {
      final book = ClientBookRepositoryFake();
      await tester.pumpApp(
        _routed(ClientScreen(clientId: await idOf(book, 'Zainab'))),
        signedInViewer: _designer,
        clientBookRepository: book,
        reducedMotion: true,
      );
      await tester.pumpAndSettle();
      expect(find.text('Waist'), findsOneWidget);
      expect(find.text('29.3 in'), findsOneWidget);
      // The actions end the list, below the rows and the history.
      await tester.scrollUntilVisible(
        iconAction('Copy Measurements'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(iconAction('Copy Measurements'), findsOneWidget);
      expect(iconAction('Measure Again'), findsOneWidget);
    });

    testWidgets('cm shows the values in centimetres', (tester) async {
      final book = ClientBookRepositoryFake();
      await tester.pumpApp(
        _routed(ClientScreen(clientId: await idOf(book, 'Zainab'))),
        signedInViewer: _designer,
        clientBookRepository: book,
        reducedMotion: true,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('cm'));
      await tester.pumpAndSettle();
      expect(find.text('74.5 cm'), findsOneWidget);
    });

    testWidgets('a client with nothing yet offers Take Measurements', (
      tester,
    ) async {
      final book = ClientBookRepositoryFake();
      await tester.pumpApp(
        _routed(ClientScreen(clientId: await idOf(book, 'Dayo'))),
        signedInViewer: _designer,
        clientBookRepository: book,
        reducedMotion: true,
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        iconAction('Take Measurements'),
        300,
        scrollable: find.byType(Scrollable).first,
      );
      expect(iconAction('Take Measurements'), findsOneWidget);
      expect(iconAction('Copy Measurements'), findsNothing);
    });

    testWidgets('loading draws skeletons before the client', (tester) async {
      final book = ClientBookRepositoryFake();
      final id = await idOf(book, 'Zainab');
      await tester.pumpApp(
        _routed(ClientScreen(clientId: id)),
        signedInViewer: _designer,
        clientBookRepository: book,
        reducedMotion: true,
      );
      expect(find.byType(Skeleton), findsWidgets);
      await tester.pumpAndSettle();
      expect(find.byType(Skeleton), findsNothing);
    });
  });

  group('Measurement Sharing', () {
    testWidgets('a request is accepted and then stopped', (tester) async {
      final book = ClientBookRepositoryFake();
      await tester.pumpApp(
        _routed(const MeasurementSharingScreen()),
        signedInViewer: _shopper,
        clientBookRepository: book,
        reducedMotion: true,
      );
      await tester.pumpAndSettle();
      expect(find.text('Requests'), findsOneWidget);
      expect(find.text('Asked to see your measurements'), findsOneWidget);
      await tester.tap(find.text('Share').first);
      await tester.pumpAndSettle();
      expect(find.text('Requests'), findsNothing);
      expect(find.text('Stop Sharing'), findsNWidgets(2));
      await tester.tap(find.text('Stop Sharing').first);
      await tester.pumpAndSettle();
      expect(
        (await book.mySharesPage()).items.where(
          (s) => s.status == ShareStatus.active,
        ),
        hasLength(1),
      );
    });

    testWidgets('a request is declined', (tester) async {
      final book = ClientBookRepositoryFake();
      await tester.pumpApp(
        _routed(const MeasurementSharingScreen()),
        signedInViewer: _shopper,
        clientBookRepository: book,
        reducedMotion: true,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Decline'));
      await tester.pumpAndSettle();
      expect(
        (await book.mySharesPage()).items.any(
          (s) => s.status == ShareStatus.declined,
        ),
        isTrue,
      );
    });
  });
}
