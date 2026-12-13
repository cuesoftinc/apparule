import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/profile/data/notification_repository_fake.dart';
import 'package:apparule/src/features/profile/domain/app_notification.dart';
import 'package:apparule/src/features/profile/presentation/notifications_screen.dart';
import 'package:apparule/src/features/profile/presentation/notifications_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/pump_app.dart';

/// A notifications repository holding 45 rows, three pages of 20.
class _Many extends NotificationRepositoryFake {
  _Many() : super(now: () => DateTime(2026, 12, 10, 12));

  final List<AppNotification> rows = <AppNotification>[
    for (var i = 0; i < 45; i++)
      AppNotification(
        id: 'n$i',
        kind: NotificationKind.like,
        payloadRef: 'post-$i',
        text: 'obi liked look number $i',
        actorUsername: 'obi',
        createdAt: DateTime(2026, 12, 10, 9).subtract(Duration(minutes: i)),
        readAt: DateTime(2026, 12, 10, 10),
      ),
  ];
  final List<String?> asked = <String?>[];
  int failPages = 0;

  @override
  Future<PagedPage<AppNotification>> notificationsPage({
    String? cursor,
  }) async {
    asked.add(cursor);
    if (cursor != null && failPages > 0) {
      failPages--;
      throw StateError('offline');
    }
    return pageOfList(rows, cursor);
  }

  @override
  Future<void> remove(String id) async => rows.removeWhere((n) => n.id == id);
}

void main() {
  Future<_Many> boot(WidgetTester tester, {int failPages = 0}) async {
    tester.view
      ..physicalSize = const Size(393, 852)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _Many()..failPages = failPages;
    await tester.pumpApp(
      reducedMotion: true,
      const NotificationsScreen(),
      notificationRepository: repo,
    );
    await tester.pumpAndSettle();
    return repo;
  }

  Future<void> drag(WidgetTester tester, double dy, {int times = 1}) async {
    for (var i = 0; i < times; i++) {
      await tester.drag(find.byType(Scrollable).first, Offset(0, dy));
      await tester.pumpAndSettle();
    }
  }

  List<AppNotification> loaded(WidgetTester tester) =>
      ProviderScope.containerOf(
        tester.element(find.byType(NotificationsScreen)),
      ).read(notificationsViewModelProvider).requireValue.items;

  testWidgets('opens on the first page, reads on near the end, no repeats', (
    tester,
  ) async {
    final repo = await boot(tester);
    expect(repo.asked, <String?>[null]);
    expect(find.textContaining('look number 0'), findsOneWidget);

    await drag(tester, -3000, times: 6);
    expect(repo.asked, <String?>[null, '20', '40']);
    expect(find.textContaining('look number 44'), findsOneWidget);
    expect(loaded(tester).map((n) => n.id), <String>[
      for (var i = 0; i < 45; i++) 'n$i',
    ]);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('a failed page shows Try Again and the retry loads it', (
    tester,
  ) async {
    final repo = await boot(tester, failPages: 1);
    await drag(tester, -3000, times: 3);
    expect(find.text('Try Again'), findsOneWidget);
    expect(loaded(tester), hasLength(20));

    await tester.tap(find.text('Try Again'));
    await tester.pumpAndSettle();
    expect(find.text('Try Again'), findsNothing);
    expect(repo.asked.where((c) => c == '20'), hasLength(2));
    expect(loaded(tester).length, greaterThan(20));
  });

  testWidgets('pull to refresh reads the first page again', (tester) async {
    final repo = await boot(tester);
    await tester.fling(
      find.byType(Scrollable).first,
      const Offset(0, 500),
      1000,
    );
    await tester.pumpAndSettle();
    expect(repo.asked.where((c) => c == null), hasLength(2));
    expect(loaded(tester), hasLength(20));
  });

  testWidgets('a cleared row stays gone', (tester) async {
    final repo = await boot(tester);
    final row = find.textContaining('look number 3');
    await tester.drag(row, const Offset(-500, 0));
    await tester.pumpAndSettle();
    expect(row, findsNothing);
    expect(loaded(tester).map((n) => n.id), isNot(contains('n3')));
    expect(repo.rows.map((n) => n.id), isNot(contains('n3')));
  });
}
