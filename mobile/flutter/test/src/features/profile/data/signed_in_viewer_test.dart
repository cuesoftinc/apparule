import 'dart:async';

import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/app/prod_overrides.dart';
import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/domain/auth_session.dart';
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

  // The payout-account read fails on purpose: the signed-in account never
  // depends on it.
  StubAdapter adapter({
    required bool designer,
    Object? band = '18_plus',
    bool staff = false,
  }) => StubAdapter(
    (options, _) => switch (options.path) {
      '/api/v1/me' => stubJson(200, <String, Object?>{
        'id': 'acct-ada',
        'username': 'ada.okafor',
        'display_name': 'Ada Okafor',
        'avatar_url': 'https://media.example/avatars/ada.jpg',
        'designer': <String, Object?>{'enabled': designer},
        'age_band': band,
        'is_staff': staff,
        'profile_location': <String, Object?>{
          'city': 'Accra',
          'state': 'Greater Accra',
          'country': 'GH',
        },
      }),
      _ => stubJson(500, <String, Object?>{}),
    },
  );

  Dio server({
    required bool designer,
    Object? band = '18_plus',
    bool staff = false,
  }) => Dio()
    ..httpClientAdapter = adapter(designer: designer, band: band, staff: staff);

  int meReads(StubAdapter stub) =>
      stub.requests.where((r) => r.options.path == '/api/v1/me').length;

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

  // The API's Everyone rule (stories.go): a designer AND age_band 18_plus;
  // a missing band is held to the under-18 rules.
  for (final (designer, band, everyone) in <(bool, Object?, bool)>[
    (true, '18_plus', true),
    (true, '13_17', false),
    (true, null, false),
    (false, '18_plus', false),
  ]) {
    test('designer $designer with band $band may post to Everyone: '
        '$everyone', () async {
      final viewer = await read(<Override>[
        apiClientProvider.overrideWithValue(
          server(designer: designer, band: band),
        ),
        ...prodOverrides(apiUrl: storeApiUrl),
      ]);
      expect(viewer.isAdult, band == '18_plus');
      expect(viewer.canPostToEveryone, everyone);
      expect(viewer.canHostLive, everyone);
      expect(viewer.canAdvertise, everyone);
    });
  }

  // live.go checkLiveHost: a designer first, then staff skip the age check;
  // stories.go and ads.go have no staff exception; events.go lets staff
  // create, and refuses a venue only from a host designer under 18.
  for (final (designer, band, staff, live, everyone, events, venue)
      in <(bool, Object?, bool, bool, bool, bool, bool)>[
        (true, null, true, true, false, true, false),
        (true, '13_17', true, true, false, true, false),
        (true, '18_plus', true, true, true, true, true),
        (false, null, true, false, false, true, true),
        (false, '18_plus', false, false, false, false, false),
        (true, '13_17', false, false, false, true, false),
        (true, '18_plus', false, true, true, true, true),
      ]) {
    test('designer $designer, band $band, staff $staff: live $live, '
        'everyone $everyone, events $events, venue $venue', () async {
      final viewer = await read(<Override>[
        apiClientProvider.overrideWithValue(
          server(designer: designer, band: band, staff: staff),
        ),
        ...prodOverrides(apiUrl: storeApiUrl),
      ]);
      expect(viewer.isStaff, staff);
      expect(viewer.canHostLive, live);
      expect(viewer.canPostToEveryone, everyone);
      expect(viewer.canAdvertise, everyone);
      expect(viewer.canHostEvents, events);
      expect(viewer.canSetEventVenue, venue);
    });
  }

  test("the account's own country comes from its profile location", () async {
    final viewer = await read(<Override>[
      apiClientProvider.overrideWithValue(server(designer: true)),
      ...prodOverrides(apiUrl: storeApiUrl),
    ]);
    expect(viewer.country, 'GH');
    expect(
      SignedInViewer.fromMe(<String, dynamic>{
        'id': 'a',
        'username': 'a',
      }).country,
      isEmpty,
    );
  });

  test('the screens and the social repositories share one /me read, and '
      'the payout account is never read', () async {
    final stub = adapter(designer: true);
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
    container.listen(authSessionProvider, (_, _) {});
    await container.read(authSessionProvider.future);
    container.listen(signedInViewerProvider, (_, _) {});
    final screens = await container.read(signedInViewerProvider.future);
    final repositories = await container.read(apiViewerProvider).me();
    expect(screens.isDesigner, isTrue);
    expect(repositories.username, screens.username);
    expect(meReads(stub), 1);
    expect(
      stub.requests.where((r) => r.options.path.contains('payout')),
      isEmpty,
    );
  });

  test('invalidating the viewer reads /me again', () async {
    final stub = adapter(designer: false);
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
    container.listen(authSessionProvider, (_, _) {});
    await container.read(authSessionProvider.future);
    container.listen(signedInViewerProvider, (_, _) {});
    await container.read(signedInViewerProvider.future);
    container.invalidate(signedInViewerProvider);
    await container.read(signedInViewerProvider.future);
    expect(meReads(stub), 2);
  });

  test('a new session reads the new account', () async {
    final sessions = StreamController<AuthSession?>();
    addTearDown(sessions.close);
    var who = 'ada.okafor';
    final stub = StubAdapter(
      (options, _) =>
          stubJson(200, <String, Object?>{'id': 'acct-$who', 'username': who}),
    );
    final container = ProviderContainer(
      overrides: <Override>[
        apiClientProvider.overrideWithValue(Dio()..httpClientAdapter = stub),
        ...prodOverrides(apiUrl: storeApiUrl),
        authSessionProvider.overrideWith((ref) => sessions.stream),
      ],
    );
    addTearDown(container.dispose);
    container.listen(signedInViewerProvider, (_, _) {});
    sessions.add(const AuthSession(uid: 'one'));
    await Future<void>.delayed(Duration.zero);
    expect(
      (await container.read(signedInViewerProvider.future)).username,
      'ada.okafor',
    );
    who = 'bisi.cole';
    sessions.add(const AuthSession(uid: 'two'));
    await Future<void>.delayed(Duration.zero);
    expect(
      (await container.read(signedInViewerProvider.future)).username,
      'bisi.cole',
    );
  });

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
      expect(viewer.isAdult, isTrue);
    });
  }
}
