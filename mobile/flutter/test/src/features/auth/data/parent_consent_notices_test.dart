import 'package:apparule/src/core/paging/paged_state.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository_fake.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/data/parent_consent_status.dart';
import 'package:apparule/src/features/auth/domain/parent_consent.dart';
import 'package:apparule/src/features/profile/data/notification_repository.dart';
import 'package:apparule/src/features/profile/domain/app_notification.dart';
import 'package:apparule/src/features/profile/presentation/notifications_view_model.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CountingConsent extends AgeConsentRepositoryFake {
  int reads = 0;

  @override
  Future<ParentConsentStatus?> parentConsent() {
    reads++;
    return super.parentConsent();
  }
}

class _Notes implements NotificationRepository {
  List<AppNotification> notes = <AppNotification>[];

  @override
  Future<PagedPage<AppNotification>> notificationsPage({
    String? cursor,
  }) async => PagedPage<AppNotification>(notes);

  @override
  Future<void> markAllRead() async {}

  @override
  Future<void> markOrderKindsRead() async {}

  @override
  Future<void> remove(String id) async {}

  @override
  Future<List<AppNotification>> unread() async => const <AppNotification>[];
}

AppNotification _note(String id, NotificationKind kind, int minutes) =>
    AppNotification(
      id: id,
      kind: kind,
      payloadRef: 'tolu',
      text: 'notice',
      actorUsername: 'Apparule',
      createdAt: DateTime.utc(2026, 12, 7, 12, minutes),
    );

/// A new approved, declined or expired notice reads the approval again, so
/// the Settings row and the hold show the answer.
void main() {
  test('a new parent approval notice reads the approval again', () async {
    SharedPreferences.setMockInitialValues(<String, Object>{});
    final consent = _CountingConsent();
    final notes = _Notes();
    final container = ProviderContainer(
      overrides: [
        ageConsentRepositoryProvider.overrideWithValue(consent),
        notificationRepositoryProvider.overrideWithValue(notes),
        authSessionProvider.overrideWithValue(const AsyncData(null)),
      ],
    );
    addTearDown(container.dispose);
    container.listen(parentConsentStatusProvider, (_, _) {});
    await container.read(parentConsentStatusProvider.future);
    final base = consent.reads;

    notes.notes = <AppNotification>[_note('a', NotificationKind.like, 1)];
    await container.read(notificationsViewModelProvider.future);
    await container.read(parentConsentStatusProvider.future);
    expect(consent.reads, base, reason: 'another kind reads nothing');

    notes.notes = <AppNotification>[
      _note('a', NotificationKind.like, 1),
      _note('b', NotificationKind.parentConsentApproved, 2),
    ];
    container.invalidate(notificationsViewModelProvider);
    await container.read(notificationsViewModelProvider.future);
    await container.read(parentConsentStatusProvider.future);
    expect(consent.reads, base + 1);

    container.invalidate(notificationsViewModelProvider);
    await container.read(notificationsViewModelProvider.future);
    await container.read(parentConsentStatusProvider.future);
    expect(consent.reads, base + 1, reason: 'the same notice reads it once');
  });
}
