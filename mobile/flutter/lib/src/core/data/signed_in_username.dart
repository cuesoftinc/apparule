import 'package:apparule/src/core/sample/viewer_persona_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// The signed-in account's username, for the own-item checks (a person never
/// sees Report on their own content). Where the app talks to the real API,
/// `fakeRepositoryOverrides` answers from `GET /me` through the existing
/// `ApiViewer`; the fake set's signed-in account is the sample persona.
final FutureProvider<String> signedInUsernameProvider = FutureProvider<String>(
  (ref) => ref.watch(viewerPersonaProvider).username,
);

/// Whether [username] is the signed-in account. An account that cannot be
/// read yet counts as someone else, so Report stays reachable and the server
/// still refuses a report on one's own content.
Future<bool> isSignedInAccount(
  ProviderContainer container,
  String? username,
) async {
  if (username == null) return false;
  try {
    return await container.read(signedInUsernameProvider.future) == username;
  } on Object {
    return false;
  }
}
