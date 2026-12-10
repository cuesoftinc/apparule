import 'package:apparule/src/core/l10n/l10n.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/core/utils/format_locale.dart';
import 'package:apparule/src/features/clients/data/client_book_repository_fake.dart';
import 'package:apparule/src/features/clients/domain/client_book.dart';
import 'package:apparule/src/features/clients/presentation/client_screen.dart';
import 'package:apparule/src/features/feed/data/post_repository_fake.dart';
import 'package:apparule/src/features/feed/domain/report_reason.dart';
import 'package:apparule/src/features/live_events/data/live_repository_fake.dart';
import 'package:apparule/src/features/live_events/presentation/live_format.dart';
import 'package:apparule/src/features/live_events/presentation/my_tickets_screen.dart';
import 'package:apparule/src/features/orders/presentation/order_action_sheets.dart';
import 'package:apparule/src/features/profile/data/notification_repository_fake.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/presentation/notifications_screen.dart';
import 'package:apparule/src/features/profile/presentation/public_profile_screen.dart';
import 'package:apparule/src/features/safety/data/safety_repository_fake.dart';
import 'package:apparule/src/features/safety/domain/report_subject.dart';
import 'package:apparule/src/features/safety/presentation/safety_sheets.dart';
import 'package:apparule/src/features/shop/presentation/shop_connect_screen.dart';
import 'package:apparule/src/features/stories/presentation/story_creator_screen.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/pump_app.dart';
import '../features/live_events/presentation/live_stubs.dart';

const Locale _ar = Locale('ar');
final AppLocalizations _l = lookupAppLocalizations(_ar);

const SignedInViewer _designer = SignedInViewer(
  id: 'acct-amara',
  username: 'amara.designs',
  displayName: 'Amara',
  isDesigner: true,
  isAdult: true,
);

const SignedInViewer _shopper = SignedInViewer(
  id: 'acc-temi',
  username: 'temi.adeyemi',
  displayName: 'Temi',
  isAdult: true,
);

final RegExp _englishMonth = RegExp(
  r'\b(Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\b',
);

Widget _routed(Widget screen) => InheritedGoRouter(
  goRouter: GoRouter(
    routes: <RouteBase>[GoRoute(path: '/', builder: (_, _) => screen)],
  ),
  child: screen,
);

void _phone(WidgetTester tester, [Size size = const Size(393, 1600)]) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

Widget _opener(void Function(BuildContext) open) => Builder(
  builder: (context) => Scaffold(
    body: Center(
      child: TextButton(
        onPressed: () => open(context),
        child: const Text('open'),
      ),
    ),
  ),
);

void main() {
  setUp(() => FormatLocale.language = 'ar');
  tearDown(() => FormatLocale.language = 'en');

  testWidgets('client book screen: dates and units are Arabic', (tester) async {
    _phone(tester);
    final book = ClientBookRepositoryFake();
    final clients = await book.clients();
    final zainab = clients.firstWhere((c) => c.name.contains('Zainab'));
    await tester.pumpApp(
      _routed(ClientScreen(clientId: zainab.id)),
      locale: _ar,
      signedInViewer: _designer,
      clientBookRepository: book,
      reducedMotion: true,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining(_englishMonth), findsNothing);
    expect(find.textContaining(' kg'), findsNothing);
  });

  testWidgets('shop connect: lead, eyebrow and back label are Arabic', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpApp(
      const ShopConnectScreen(),
      locale: _ar,
      signedInViewer: _designer,
      reducedMotion: true,
    );
    await tester.pumpAndSettle();
    expect(find.text('Connect a Cueprise Store'), findsNothing);
    expect(find.textContaining('Add the https address'), findsNothing);
    expect(find.text(_l.miscShopConnectEyebrow), findsOneWidget);
    expect(find.text(_l.miscShopConnectLead), findsOneWidget);
    expect(find.bySemanticsLabel('Back'), findsNothing);
  });

  testWidgets('public profile: designer meta line is Arabic', (tester) async {
    _phone(tester, const Size(390, 1600));
    final pinned = DateTime.utc(2026, 7, 22, 12);
    await tester.pumpApp(
      const PublicProfileScreen(username: 'maisonadaora'),
      locale: _ar,
      reducedMotion: true,
      postRepository: PostRepositoryFake(now: () => pinned),
      overrides: <Override>[
        clockProvider.overrideWith(
          (ref) =>
              () => pinned,
        ),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Made to Measure'), findsNothing);
    expect(find.textContaining('Ready in'), findsNothing);
    expect(find.textContaining(_l.feedMadeToMeasure), findsWidgets);
  });

  testWidgets('notification rows: group headings are Arabic', (tester) async {
    _phone(tester);
    DateTime now() => DateTime(2026, 7, 22, 12);
    await tester.pumpApp(
      const NotificationsScreen(),
      locale: _ar,
      reducedMotion: true,
      notificationRepository: NotificationRepositoryFake(now: now),
      overrides: <Override>[clockProvider.overrideWith((ref) => now)],
    );
    await tester.pumpAndSettle();
    expect(find.text('New'), findsNothing);
    expect(find.text('Earlier'), findsNothing);
    expect(find.text(_l.notificationsNew), findsOneWidget);
  });

  testWidgets('order action sheets: quote sheet is Arabic', (
    tester,
  ) async {
    _phone(tester, const Size(393, 1000));
    await tester.pumpApp(
      _opener(
        (context) => showQuoteSheet(context, currency: 'NGN'),
      ),
      locale: _ar,
      reducedMotion: true,
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text(_l.quoteSheetTitle), findsWidgets);
    expect(find.text('Submit Quote'), findsNothing);
    expect(find.textContaining(_englishMonth), findsNothing);
  });

  testWidgets('order action sheets: ship sheet is Arabic', (tester) async {
    _phone(tester, const Size(393, 1000));
    await tester.pumpApp(
      _opener((context) => showShipSheet(context)),
      locale: _ar,
      reducedMotion: true,
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text(_l.shipSheetTitle), findsWidgets);
  });

  testWidgets('safety sheets: report reasons are Arabic', (tester) async {
    _phone(tester, const Size(393, 852));
    await tester.pumpApp(
      _opener(
        (context) => showReportSheet(
          context,
          const ReportSubject(ReportSubjectKind.post, 'post-1'),
        ),
      ),
      locale: _ar,
      safetyRepository: SafetyRepositoryFake(),
      reducedMotion: true,
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Not fashion'), findsNothing);
    expect(find.text('Submit Report'), findsNothing);
    expect(find.text(_l.reportReasonNotFashion), findsOneWidget);
  });

  testWidgets('story creator: tool names are Arabic', (tester) async {
    _phone(tester, const Size(393, 852));
    await tester.pumpApp(
      const StoryCreatorScreen(),
      locale: _ar,
      reducedMotion: true,
      signedInViewer: _shopper,
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Take photo'), findsNothing);
    expect(find.bySemanticsLabel(_l.storyShutterLabel), findsWidgets);
  });

  testWidgets('live tickets: date block and meta line are Arabic', (
    tester,
  ) async {
    _phone(tester);
    final fake = EventRepositoryFake();
    await fake.checkout(
      'evt-afw-showcase',
      tierId: 'tier-afw-free',
      quantity: 1,
    );
    await tester.pumpApp(
      const MyTicketsScreen(),
      locale: _ar,
      reducedMotion: true,
      liveRepository: StubLive(),
      eventRepository: StubEvents(inner: fake),
      signedInViewer: _shopper,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Code APP-'), findsNothing);
    expect(find.textContaining(_englishMonth), findsNothing);
    expect(find.text('My Tickets'), findsNothing);
  });

  test('liveDateRange and liveDay follow the locale', () {
    final first = DateTime(2026, 12, 12);
    final last = DateTime(2026, 12, 13);
    expect(liveDay(first), isNot(matches(_englishMonth)));
    expect(
      liveDateRange(_l, first, last),
      isNot(matches(_englishMonth)),
    );
    expect(liveDateRange(_l, first, last), isNot(contains(' to ')));
  });
}
