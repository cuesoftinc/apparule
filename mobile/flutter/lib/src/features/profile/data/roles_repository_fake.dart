import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/data/fail_next_seam.dart';
import 'package:apparule/src/features/profile/data/roles_repository.dart';

/// In-memory roles: switching persists for the provider's lifetime, and the
/// organiser role is refused under 18 the way the API refuses it.
class RolesRepositoryFake with FailNextSeam implements RolesRepository {
  RolesRepositoryFake({
    Set<String> roles = const <String>{},
    bool Function()? isAdult,
  }) : _roles = <String>{...roles},
       _isAdult = isAdult ?? (() => true);

  final Set<String> _roles;
  final bool Function() _isAdult;

  @override
  Future<Set<String>> roles() async => <String>{..._roles};

  @override
  Future<Set<String>> enable(String role) async {
    maybeFailNext();
    if (!switchableRoles.contains(role)) {
      throw ApiFailure('Unknown role', status: 400, code: 'unknown_role');
    }
    if (role == organiserRole && !_isAdult()) {
      throw NoAccessError('Organisers must be 18 or over', reason: 'age_band');
    }
    _roles.add(role);
    return <String>{..._roles};
  }

  @override
  Future<Set<String>> disable(String role) async {
    maybeFailNext();
    _roles.remove(role);
    return <String>{..._roles};
  }
}
