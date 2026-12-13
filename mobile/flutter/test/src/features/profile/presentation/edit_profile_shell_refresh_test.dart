import 'dart:convert';

import 'package:apparule/src/app/prod_overrides.dart';
import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/domain/auth_session.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:apparule/src/features/profile/presentation/edit_profile_view_model.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../../tool/store/prod_env_policy.dart';
import '../../../../helpers/stub_dio.dart';

/// The shell's tab bar and rail draw the avatar and name from the signed-in
/// account; a saved profile edit reads `/me` again so they never keep the
/// old ones.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('a saved profile edit refreshes the shell avatar and name', () async {
    var name = 'Ada Okafor';
    var avatar = 'https://media.example/avatars/ada.jpg';
    Map<String, Object?> me() => <String, Object?>{
      'id': 'acct-ada',
      'username': 'ada.okafor',
      'display_name': name,
      'avatar_url': avatar,
      'designer': <String, Object?>{'enabled': false},
      'age_band': '18_plus',
    };
    final stub = StubAdapter((options, body) {
      if (options.path != '/api/v1/me') {
        return stubJson(500, <String, Object?>{});
      }
      if (options.method == 'PATCH') {
        final sent = jsonDecode(body) as Map<String, dynamic>;
        name = sent['display_name'] as String;
        avatar = 'https://media.example/avatars/ada-2.jpg';
      }
      return stubJson(200, me());
    });
    final container = ProviderContainer(
      overrides: <Override>[
        apiClientProvider.overrideWithValue(Dio()..httpClientAdapter = stub),
        ...prodOverrides(apiUrl: storeApiUrl),
        authSessionProvider.overrideWith(
          (ref) => Stream.value(const AuthSession(uid: 'acct-ada')),
        ),
      ],
    );
    addTearDown(container.dispose);
    container
      ..listen(authSessionProvider, (_, _) {})
      ..listen(signedInViewerProvider, (_, _) {})
      ..listen(editProfileViewModelProvider, (_, _) {});
    await container.read(authSessionProvider.future);
    final before = await container.read(signedInViewerProvider.future);
    expect(before.displayName, 'Ada Okafor');
    expect(before.avatarUrl, 'https://media.example/avatars/ada.jpg');
    await container.read(editProfileViewModelProvider.future);

    await container
        .read(editProfileViewModelProvider.notifier)
        .save(displayName: 'Ada O.', bio: '', city: '', state: '');

    final after = await container.read(signedInViewerProvider.future);
    expect(after.displayName, 'Ada O.');
    expect(after.avatarUrl, 'https://media.example/avatars/ada-2.jpg');
  });
}
