import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Counts the API's `parent_consent_pending` refusals (a 13 to 17 account
/// whose parent or guardian has not approved it yet), so the app can say why
/// an action did not go through wherever it was tried.
final NotifierProvider<ParentConsentRefusals, int>
parentConsentRefusalsProvider = NotifierProvider<ParentConsentRefusals, int>(
  ParentConsentRefusals.new,
);

class ParentConsentRefusals extends Notifier<int> {
  @override
  int build() => 0;

  void refused() => state++;
}

/// The API's 403 reason for an account that waits for its parent.
const String parentConsentPendingReason = 'parent_consent_pending';

/// Whether [body] is the API's refusal for an account that waits for its
/// parent.
bool isParentConsentRefusal(int? status, Object? body) {
  if (status != 403 || body is! Map || body['error'] is! Map) return false;
  final details = (body['error'] as Map)['details'];
  return details is Map && details['reason'] == parentConsentPendingReason;
}
