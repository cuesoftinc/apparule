import 'package:apparule/src/features/auth/data/age_consent_repository.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/domain/parent_consent.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The signed-in account's parent approval (Settings reads it); null for an
/// account that needs none. Read again on a new session.
final FutureProvider<ParentConsentStatus?> parentConsentStatusProvider =
    FutureProvider<ParentConsentStatus?>((ref) {
      ref.watch(authSessionProvider);
      return ref.watch(ageConsentRepositoryProvider).parentConsent();
    });
