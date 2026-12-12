import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository.dart';
import 'package:apparule/src/features/auth/domain/parent_consent.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The age step without an engine: the answer is kept as a local flag per
/// account (SharedPreferences, like the other UI flags) and the parent's
/// address and name are recorded in memory only. Nothing is emailed; a 13 to
/// 17 answer waits for approval until [approve] (tests) says otherwise. An
/// under-13 answer is refused and stores nothing.
class AgeConsentRepositoryFake implements AgeConsentRepository {
  /// `account` names the signed-in account the answer belongs to; without
  /// one (unit tests) there is a single answer.
  AgeConsentRepositoryFake({this._account});

  static const String _doneKey = 'age_consent_done';

  final String? Function()? _account;

  /// The flag that says [account] has answered (tests seed it).
  static String doneKeyFor(String account) => '$_doneKey:$account';

  String get _key {
    final account = _account?.call();
    return account == null ? _doneKey : doneKeyFor(account);
  }

  /// The parent addresses asked so far, newest last — for test assertions.
  final List<String> parentRequests = <String>[];

  /// The parent names given with each request, in the same order.
  final List<String> parentNames = <String>[];

  /// How many under-13 answers were refused (nothing is stored for them).
  int under13Refusals = 0;

  /// When set, the next 13 to 17 answer or new link throws it, as the engine
  /// refuses one (tests).
  Error? refuseWith;

  /// Who declined, as the engine keeps it: a new link goes only there.
  String? _declinedBy;

  ParentConsentStatus? _status;

  @override
  Future<bool> isDone() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_key) ?? false;
  }

  @override
  Future<bool> bodyOwed() async => false;

  @override
  Future<void> confirmAdult() async {
    _status = null;
    await _markDone();
  }

  @override
  Future<void> declareUnder13() async {
    under13Refusals++;
    throw ApiFailure(
      'Apparule is for people 13 and over',
      status: 422,
      code: 'under_13',
    );
  }

  @override
  Future<void> requestParentConsent(
    String parentEmail, {
    required String parentName,
  }) async {
    _refuse();
    _record(parentEmail, parentName);
    await _markDone();
  }

  @override
  Future<ParentConsentStatus?> parentConsent() async => _status;

  @override
  Future<ParentConsentStatus?> sendParentConsent(
    String parentEmail, {
    required String parentName,
  }) async {
    if (_status?.state == ParentConsentState.approved) return _status;
    _refuse();
    final declinedBy = _declinedBy;
    if (declinedBy != null && declinedBy != parentEmail.trim().toLowerCase()) {
      throw ApiFailure(
        'Only the parent who declined can be asked again',
        status: 409,
        code: 'parent_consent_declined',
      );
    }
    _record(parentEmail, parentName);
    return _status;
  }

  /// Sets the approval as a parent's answer would (tests and goldens).
  void approve({bool declined = false}) {
    final current = _status;
    if (current == null) return;
    if (declined) _declinedBy = current.parentEmail;
    _status = ParentConsentStatus(
      state: declined
          ? ParentConsentState.declined
          : ParentConsentState.approved,
      parentEmail: current.parentEmail,
      parentName: current.parentName,
      sentAt: current.sentAt,
      declinedBy: _declinedBy,
    );
  }

  /// The newest link ran out before anyone answered (tests and goldens).
  void expire() {
    final current = _status;
    if (current == null) return;
    _status = ParentConsentStatus(
      state: current.state,
      parentEmail: current.parentEmail,
      parentName: current.parentName,
      sentAt: current.sentAt,
      expiresAt: current.expiresAt,
      expired: true,
      declinedBy: current.declinedBy,
    );
  }

  void _refuse() {
    final error = refuseWith;
    if (error == null) return;
    refuseWith = null;
    throw error;
  }

  void _record(String parentEmail, String parentName) {
    parentRequests.add(parentEmail);
    parentNames.add(parentName);
    final now = DateTime.now();
    _status = ParentConsentStatus(
      state: ParentConsentState.pending,
      parentEmail: parentEmail,
      parentName: parentName,
      sentAt: now,
      expiresAt: now.add(const Duration(days: 7)),
      declinedBy: _declinedBy,
    );
  }

  Future<void> _markDone() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_key, true);
  }
}
