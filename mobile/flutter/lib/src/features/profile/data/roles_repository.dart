import 'package:apparule/src/features/profile/data/roles_repository_fake.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The wire name of the event organiser role.
const String organiserRole = 'organiser';

/// The wire name of the model role.
const String modelRole = 'model';

/// The wire name of the press role: switched on by saving a press profile.
const String pressRole = 'press';

/// The wire name of the buyer role: switched on by saving a buyer profile.
const String buyerRole = 'buyer';

/// Every role an account can switch on or off, in the order Settings lists
/// them.
const List<String> switchableRoles = <String>[organiserRole, modelRole];

/// The account roles beside the designer switch: `GET /me` carries them,
/// `PUT`/`DELETE /me/roles/{role}` switch one.
abstract class RolesRepository {
  /// The signed-in account's roles.
  Future<Set<String>> roles();

  /// Switches [role] on (idempotent); the organiser role needs an account
  /// aged 18 and over and is refused with a no-access error (reason
  /// `age_band`) otherwise.
  Future<Set<String>> enable(String role);

  /// Switches [role] off (idempotent).
  Future<Set<String>> disable(String role);
}

/// Overridden per entrypoint (di.dart); a scope that sets none reads the
/// in-memory fake.
final Provider<RolesRepository> rolesRepositoryProvider =
    Provider<RolesRepository>((ref) => RolesRepositoryFake());

/// The signed-in account's roles, `organiser` and `model` among them. Reads
/// `AsyncValue<Set<String>>`; [MyRoles.enable] and [MyRoles.disable] change
/// them.
final AsyncNotifierProvider<MyRoles, Set<String>> myRolesProvider =
    AsyncNotifierProvider<MyRoles, Set<String>>(MyRoles.new);

class MyRoles extends AsyncNotifier<Set<String>> {
  @override
  Future<Set<String>> build() => ref.watch(rolesRepositoryProvider).roles();

  Future<void> enable(String role) async {
    final next = await ref.read(rolesRepositoryProvider).enable(role);
    if (ref.mounted) state = AsyncData<Set<String>>(next);
  }

  Future<void> disable(String role) async {
    final next = await ref.read(rolesRepositoryProvider).disable(role);
    if (ref.mounted) state = AsyncData<Set<String>>(next);
  }
}
