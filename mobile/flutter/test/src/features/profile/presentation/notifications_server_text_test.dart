import 'dart:async';

import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/profile/data/notification_repository_api.dart';
import 'package:apparule/src/features/profile/data/notification_repository_fake.dart';
import 'package:apparule/src/features/profile/domain/app_notification.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/recording_dio.dart';
import '../../../../helpers/reduced_motion.dart';

DateTime _now() => DateTime(2026, 12, 10, 12);

class _Notes extends NotificationRepositoryFake {
  _Notes(this.rows) : super(now: _now);

  final List<AppNotification> rows;

  @override
  Future<PagedPage<AppNotification>> notificationsPage({
    String? cursor,
  }) async => PagedPage<AppNotification>(rows);
}

AppNotification _note({
  required String id,
  required NotificationKind kind,
  required String text,
  String actor = 'ada.designs',
  String? actorDisplayName,
  Map<String, String> params = const <String, String>{},
}) => AppNotification(
  id: id,
  kind: kind,
  payloadRef: 'ref-$id',
  text: text,
  actorUsername: actor,
  actorDisplayName: actorDisplayName,
  createdAt: _now().subtract(const Duration(hours: 3)),
  params: params,
);

void main() {
  Future<void> open(WidgetTester tester, List<AppNotification> rows) async {
    disableTestAnimations(tester);
    tester.view.physicalSize = const Size(390, 1600);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await pumpBootedApp(
      tester,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      notificationRepository: _Notes(rows),
      overrides: <Override>[clockProvider.overrideWith((ref) => _now)],
    );
    unawaited(routerOf(tester).push(const NotificationsRoute().location));
    await tester.pumpAndSettle();
  }

  testWidgets('a row names its sender by display name, never the raw handle', (
    tester,
  ) async {
    await open(tester, <AppNotification>[
      _note(
        id: 'order',
        kind: NotificationKind.statusChange,
        text: 'Test started work on your order #APR-1598',
        actor: 'member_dcd33b',
        actorDisplayName: 'Test',
      ),
    ]);
    expect(find.textContaining('member_dcd33b'), findsNothing);
    expect(find.text('Test'), findsWidgets);
  });

  testWidgets('an event reminder in any language leads with the event the '
      'server names and shows the rest of its sentence', (tester) async {
    await open(tester, <AppNotification>[
      _note(
        id: 'fr',
        kind: NotificationKind.eventReminder,
        text: 'Soirée Aso Oke commence demain',
        params: <String, String>{'event': 'Soirée Aso Oke', 'when': 'tomorrow'},
      ),
      _note(
        id: 'ar',
        kind: NotificationKind.eventReminder,
        text: 'تبدأ ليلة الأسو أوكي اليوم',
        actor: 'kemi.asoebi',
        params: <String, String>{'event': 'ليلة الأسو أوكي', 'when': 'today'},
      ),
    ]);

    // The name is the event, the detail the sentence without it.
    expect(find.text('Soirée Aso Oke'), findsOneWidget);
    expect(find.textContaining('commence demain'), findsOneWidget);
    // An Arabic sentence leads with its verb, so the whole sentence reads
    // under the host and nothing is cut from it.
    expect(find.text('kemi.asoebi'), findsOneWidget);
    expect(find.textContaining('تبدأ ليلة الأسو أوكي اليوم'), findsOneWidget);
  });

  testWidgets('a sentence that leads with the person splits at the name in '
      'any language', (tester) async {
    await open(tester, <AppNotification>[
      _note(
        id: 'sw',
        kind: NotificationKind.follow,
        text: 'ada.designs ameanza kukufuata',
      ),
    ]);

    expect(find.text('ada.designs'), findsWidgets);
    expect(find.textContaining('ameanza kukufuata'), findsOneWidget);
  });

  test('the API repository reads the params of a row and an older row has '
      'none', () async {
    final rig = RecordingDio(
      (options, body) => jsonReply(200, <String, Object?>{
        'items': <Object?>[
          <String, Object?>{
            'id': 'n1',
            'kind': 'event_reminder',
            'payload_ref': 'evt-1',
            'text': 'Aso Oke Runway starts tomorrow',
            'params': <String, Object?>{
              'event': 'Aso Oke Runway',
              'when': 'tomorrow',
            },
            'actor': <String, Object?>{'username': 'kemi.asoebi'},
            'created_at': '2026-12-10T09:00:00Z',
          },
          <String, Object?>{
            'id': 'n2',
            'kind': 'follow',
            'payload_ref': 'ada',
            'text': 'ada started following you',
            'actor': <String, Object?>{'username': 'ada'},
            'created_at': '2026-12-10T08:00:00Z',
          },
        ],
        'next_cursor': null,
      }),
    );
    final rows = (await NotificationRepositoryApi(
      dio: rig.dio,
    ).notificationsPage()).items;

    expect(rows[0].params, <String, String>{
      'event': 'Aso Oke Runway',
      'when': 'tomorrow',
    });
    expect(rows[1].params, isEmpty);
  });
}
