import 'package:apparule/src/core/data/persistence_service.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/domain/parent_consent.dart';
import 'package:apparule/src/features/profile/data/notification_repository.dart';
import 'package:apparule/src/features/profile/domain/app_notification.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The signed-in account's parent approval (the router's hold and Settings
/// read it); null for an account that needs none. Read again on a new
/// session, and when a new approved, declined or expired notice arrives.
final FutureProvider<ParentConsentStatus?> parentConsentStatusProvider =
    FutureProvider<ParentConsentStatus?>((ref) {
      // Read again for another account, not for a new name or picture.
      ref
        ..watch(authSessionProvider.select((session) => session.value?.uid))
        ..watch(parentConsentNoticesProvider);
      return ref.watch(ageConsentRepositoryProvider).parentConsent();
    });

/// The newest parent approval notice the app has loaded; a new one reads the
/// approval again.
final NotifierProvider<ParentConsentNotices, String?>
parentConsentNoticesProvider = NotifierProvider<ParentConsentNotices, String?>(
  ParentConsentNotices.new,
);

class ParentConsentNotices extends Notifier<String?> {
  @override
  String? build() => null;

  /// Notes the newest parent approval notice in [notifications].
  void seen(Iterable<AppNotification> notifications) {
    AppNotification? newest;
    for (final note in notifications) {
      if (!note.kind.isParentConsentKind) continue;
      if (newest == null || note.createdAt.isAfter(newest.createdAt)) {
        newest = note;
      }
    }
    if (newest != null && newest.id != state) state = newest.id;
  }
}

/// Whether the signed-in account is held on Parent Approval. Once the
/// approval has been read, it decides; until then (a cold start loading, or
/// offline) the account is held unless this device last read it as needing
/// no approval ([parentClearedAccountProvider]): the hold fails closed.
bool parentHeld(Ref ref) {
  final status = ref.read(parentConsentStatusProvider);
  if (status.hasValue) return status.value?.waiting ?? false;
  final uid = ref.read(authSessionProvider).value?.uid;
  return uid == null || ref.read(parentClearedAccountProvider).value != uid;
}

/// The account this device last read as needing no parent approval.
final AsyncNotifierProvider<ParentClearedAccount, String?>
parentClearedAccountProvider =
    AsyncNotifierProvider<ParentClearedAccount, String?>(
      ParentClearedAccount.new,
    );

class ParentClearedAccount extends AsyncNotifier<String?> {
  @override
  Future<String?> build() =>
      ref.watch(persistenceServiceProvider).readParentClearedUid();

  /// Records the approval just read for [uid]: cleared, or held.
  Future<void> record(String uid, {required bool held}) async {
    final next = held ? null : uid;
    if (state.value == next && state.hasValue) return;
    state = AsyncData<String?>(next);
    await ref.read(persistenceServiceProvider).writeParentClearedUid(next);
  }
}

/// The parent approval notices (approved, declined, expired), newest first:
/// Parent Approval lists them, held or not. A new one reads the approval
/// again ([parentConsentNoticesProvider]).
final FutureProvider<List<AppNotification>> parentConsentNoticeListProvider =
    FutureProvider<List<AppNotification>>((ref) async {
      ref.watch(authSessionProvider.select((session) => session.value?.uid));
      final all =
          (await ref.watch(notificationRepositoryProvider).notificationsPage())
              .items;
      final notices = <AppNotification>[
        for (final note in all)
          if (note.kind.isParentConsentKind) note,
      ]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
      ref.read(parentConsentNoticesProvider.notifier).seen(notices);
      return notices;
    });
