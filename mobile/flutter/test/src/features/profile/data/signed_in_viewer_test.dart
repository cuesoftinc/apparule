import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/app/prod_overrides.dart';
import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository_fake.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../../../tool/store/prod_env_policy.dart';
import '../../../../helpers/in_memory_persistence.dart';
import '../../../../helpers/stub_dio.dart';

/// The signed-in account is `GET /api/v1/me` in a store build and the
/// sample persona only on the dev fake set.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<SignedInViewer> read(List<Override> overrides) async {
    final container = ProviderContainer(overrides: overrides);
    addTearDown(container.dispose);
    final subscription = container.listen(
      signedInViewerProvider.future,
      (_, _) {},
    );
    addTearDown(subscription.close);
    return subscription.read();
  }

  Dio server({required bool designer}) => Dio()
    ..httpClientAdapter = StubAdapter(
      (options, _) => switch (options.path) {
        '/api/v1/me' => stubJson(200, <String, Object?>{
          'id': 'acct-ada',
          'username': 'ada.okafor',
          'display_name': 'Ada Okafor',
          'avatar_url': 'https://media.example/avatars/ada.jpg',
          'designer': <String, Object?>{'enabled': designer},
        }),
        '/api/v1/designer/payout-account' => stubJson(200, <String, Object?>{
          'kyc_state': 'none',
        }),
        _ => stubJson(404, <String, Object?>{}),
      },
    );

  for (final designer in <bool>[true, false]) {
    test('a store build reads the account and its role from /me '
        '(designer: $designer)', () async {
      final viewer = await read(<Override>[
        apiClientProvider.overrideWithValue(server(designer: designer)),
        ...prodOverrides(apiUrl: storeApiUrl),
      ]);
      expect(viewer.username, 'ada.okafor');
      expect(viewer.displayName, 'Ada Okafor');
      expect(viewer.avatarUrl, 'https://media.example/avatars/ada.jpg');
      expect(viewer.isDesigner, designer);
      expect(viewer.owns('ada.okafor'), isTrue);
      expect(viewer.owns(ViewerPersona.shopper.username), isFalse);
    });
  }

  test('a signed-out store build owns nothing', () async {
    final dio = Dio()
      ..httpClientAdapter = StubAdapter(
        (options, _) => stubJson(401, <String, Object?>{}),
      );
    final container = ProviderContainer(
      overrides: <Override>[
        apiClientProvider.overrideWithValue(dio),
        ...prodOverrides(apiUrl: storeApiUrl),
      ],
    );
    addTearDown(container.dispose);
    expect(await viewerOwns(container, ''), isFalse);
    expect(await viewerOwns(container, 'ada.okafor'), isFalse);
  });

  for (final persona in ViewerPersona.values) {
    test('the dev fake set signs in as the ${persona.name} persona', () async {
      final viewer = await read(
        fakeRepositoryOverrides(
          persistenceService: InMemoryPersistenceService(),
          viewerPersona: persona,
          earningsRepository: EarningsRepositoryFake(
            viewer: persona.username,
            resolveDelay: Duration.zero,
          ),
        ),
      );
      expect(viewer.username, persona.username);
      expect(viewer.displayName, persona.person.displayName);
      expect(viewer.avatarUrl, persona.person.avatarAsset);
      expect(viewer.isDesigner, persona.isDesigner);
    });
  }
}
