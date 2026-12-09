import 'dart:async';

import 'package:apparule/src/app/di.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/auth/domain/auth_session.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository_api.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository_fake.dart';
import 'package:apparule/src/features/profile/data/signed_in_viewer.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/in_memory_persistence.dart';

void main() {
  late StreamController<AuthSession?> sessions;
  late ProviderContainer container;

  setUp(() {
    sessions = StreamController<AuthSession?>();
    addTearDown(sessions.close);
  });

  ProviderContainer build({required bool apiSocial}) {
    container = ProviderContainer(
      overrides: <Override>[
        ...fakeRepositoryOverrides(
          apiSocial: apiSocial,
          persistenceService: InMemoryPersistenceService(),
        ),
        authSessionProvider.overrideWith((ref) => sessions.stream),
      ],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('the social repositories are the API ones only when asked', () {
    expect(
      build(apiSocial: true).read(conversationRepositoryProvider),
      isA<ConversationRepositoryApi>(),
    );
    expect(
      build(apiSocial: false).read(conversationRepositoryProvider),
      isA<ConversationRepositoryFake>(),
    );
  });

  test('a new account gets a new viewer and fresh repositories', () async {
    build(apiSocial: true);
    container.listen(authSessionProvider, (_, _) {});
    sessions.add(const AuthSession(uid: 'one'));
    await Future<void>.delayed(Duration.zero);
    final viewerOne = container.read(apiViewerProvider);
    final repoOne = container.read(conversationRepositoryProvider);
    expect(container.read(apiViewerProvider), same(viewerOne));
    sessions
      ..add(null)
      ..add(const AuthSession(uid: 'two'));
    await Future<void>.delayed(Duration.zero);
    expect(container.read(apiViewerProvider), isNot(same(viewerOne)));
    expect(
      container.read(conversationRepositoryProvider),
      isNot(same(repoOne)),
    );
  });

  test('the same account with a refreshed session keeps its viewer', () async {
    build(apiSocial: true);
    container.listen(authSessionProvider, (_, _) {});
    sessions.add(const AuthSession(uid: 'one'));
    await Future<void>.delayed(Duration.zero);
    final viewer = container.read(apiViewerProvider);
    sessions.add(const AuthSession(uid: 'one', email: 'one@example.com'));
    await Future<void>.delayed(Duration.zero);
    expect(container.read(apiViewerProvider), same(viewer));
  });
}
