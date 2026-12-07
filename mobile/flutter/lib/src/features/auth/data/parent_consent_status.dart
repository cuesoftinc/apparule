import 'package:apparule/src/features/auth/data/age_consent_repository.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/domain/parent_consent.dart';
import 'package:apparule/src/features/profile/domain/app_notification.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The signed-in account's parent approval (the router's hold and Settings
/// read it); null for an account that needs none. Read again on a new
/// session, and when a new approved, declined or expired notice arrives.
final FutureProvider<ParentConsentStatus?> parentConsentStatusProvider =
    FutureProvider<ParentConsentStatus?>((ref) {
      ref
        ..watch(authSessionProvider)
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
