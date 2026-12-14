import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/ui/flat_list.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository_fake.dart';
import 'package:apparule/src/features/auth/data/parent_consent_status.dart';
import 'package:apparule/src/features/auth/domain/parent_consent.dart';
import 'package:apparule/src/features/auth/presentation/parent_consent_screen.dart';
import 'package:apparule/src/features/profile/data/notification_repository.dart';
import 'package:apparule/src/features/profile/domain/app_notification.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../../helpers/pump_app.dart';

class _Notes implements NotificationRepository {
  List<AppNotification> notes = <AppNotification>[];
  int reads = 0;

  @override
  Future<PagedPage<AppNotification>> notificationsPage({
    String? cursor,
  }) async {
    reads++;
    return PagedPage<AppNotification>(notes);
  }

  @override
  Future<void> markAllRead() async {}

  @override
  Future<void> markOrderKindsRead() async {}

  @override
  Future<void> remove(String id) async {}

  @override
  Future<List<AppNotification>> unread() async => const <AppNotification>[];
}

class _CountingConsent extends AgeConsentRepositoryFake {
  int reads = 0;

  @override
  Future<ParentConsentStatus?> parentConsent() {
    reads++;
    return super.parentConsent();
  }
}

AppNotification _note(String id, NotificationKind kind, String text, int h) =>
    AppNotification(
      id: id,
      kind: kind,
      payloadRef: 'tolu',
      text: text,
      actorUsername: 'Apparule',
      createdAt: DateTime.now().subtract(Duration(hours: h)),
    );

const _declinedText =
    'Your parent or guardian declined your account. '
    'You can ask them again from Parent Approval.';
const _likeText = 'someone liked your look';

/// The held Parent Approval screen lists the parent's answers (the notices a
/// held account can still load), reads them again when the app comes back,
/// and a new one reads the approval again. The address the link went to is
/// shown whole, the date on its own line.
void main() {
  Future<(_Notes, _CountingConsent, ProviderContainer)> pump(
    WidgetTester tester, {
    String parent = 'mum@example.com',
    Size size = const Size(390, 1400),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final notes = _Notes()
      ..notes = <AppNotification>[
        _note('n1', NotificationKind.parentConsentDeclined, _declinedText, 2),
        _note('n0', NotificationKind.like, _likeText, 1),
      ];
    final consent = _CountingConsent();
    await tester.pumpApp(
      const ParentConsentScreen(held: true),
      notificationRepository: notes,
      ageConsentRepository: consent,
    );
    final container = ProviderScope.containerOf(
      tester.element(find.byType(ParentConsentScreen)),
    );
    await tester.runAsync(
      () => consent.requestParentConsent(parent, parentName: 'Ada Mum'),
    );
    consent.approve(declined: true);
    container.invalidate(parentConsentStatusProvider);
    await tester.pumpAndSettle();
    return (notes, consent, container);
  }

  testWidgets('a held teen sees its parent answer, and only that', (
    tester,
  ) async {
    await pump(tester);

    expect(find.text('Notices'), findsOneWidget);
    expect(find.text(_declinedText), findsOneWidget);
    expect(find.text(_likeText), findsNothing);
  });

  testWidgets('a new notice reads the approval again', (tester) async {
    final (notes, consent, container) = await pump(tester);
    final before = consent.reads;
    notes.notes = <AppNotification>[
      _note(
        'n2',
        NotificationKind.parentConsentApproved,
        'Your parent or guardian approved your account.',
        0,
      ),
      ...notes.notes,
    ];
    container.invalidate(parentConsentNoticeListProvider);
    await tester.pumpAndSettle();

    expect(consent.reads, greaterThan(before));
    expect(
      find.text('Your parent or guardian approved your account.'),
      findsWidgets,
    );
  });

  testWidgets('coming back to the app reads the notices again', (tester) async {
    final (notes, _, _) = await pump(tester);
    final before = notes.reads;
    <AppLifecycleState>[
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ].forEach(tester.binding.handleAppLifecycleStateChanged);
    await tester.pumpAndSettle();

    expect(notes.reads, greaterThan(before));
  });

  testWidgets('the address is shown whole with the date under it', (
    tester,
  ) async {
    const long = 'grandmother.and.guardian@family-example.co.uk';
    await pump(tester, parent: long, size: const Size(320, 1400));

    final row = find.byKey(const ValueKey<String>('parent-consent-sent-to'));
    expect(row, findsOneWidget);
    final flat = tester.widget<AppFlatRow>(row);
    expect(flat.value, isNull);
    expect(flat.detail, startsWith('Ada Mum\n$long\n'));
    expect(flat.detail, contains('Sent '));
    expect(flat.detail, matches(RegExp(r'\nSent \d{1,2} [A-Z][a-z]+ \d{4}$')));
    final text = find.descendant(of: row, matching: find.textContaining(long));
    final shown = tester.widget<Text>(text);
    expect(shown.maxLines, isNull);
    expect(shown.overflow, isNot(TextOverflow.ellipsis));
    expect(tester.takeException(), isNull);
  });
}
