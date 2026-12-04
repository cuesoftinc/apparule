import 'package:apparule/src/features/auth/data/age_consent_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Stands in for the missing parental-consent endpoint: the answer is kept
/// as a local flag (SharedPreferences, like the other UI flags) and the
/// parent's address is recorded in memory only. Nothing is emailed.
class AgeConsentRepositoryFake implements AgeConsentRepository {
  static const String _doneKey = 'age_consent_done';

  /// The parent addresses asked so far, newest last — for test assertions.
  final List<String> parentRequests = <String>[];

  @override
  Future<bool> isDone() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_doneKey) ?? false;
  }

  @override
  Future<void> confirmAdult() => _markDone();

  @override
  Future<void> requestParentConsent(String parentEmail) async {
    parentRequests.add(parentEmail);
    await _markDone();
  }

  Future<void> _markDone() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_doneKey, true);
  }
}
