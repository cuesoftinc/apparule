import 'dart:convert';

import 'package:apparule/src/app/app.dart';
import 'package:apparule/src/app/prod_overrides.dart';
import 'package:apparule/src/app/provider_retry.dart';
import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/features/push/data/push_service_fake.dart';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../helpers/in_memory_persistence.dart';

// N250: a signed-in launch on the owner's iPhone sent GET /me six times and
// read notifications, device registration and the vault twice each. Every
// launch below runs the production repository set over a counting network
// and fails when any request is sent more than once.

/// A token whose `exp` is far off, so the kept session opens the launch.
const String _token = 'header.eyJleHAiOjQxMDI0NDQ4MDB9.signature';

Map<String, Object?> _me({String displayName = 'Temitope Adeyemi'}) =>
    <String, Object?>{
      'id': 'acct-1',
      'email': 'temi.adeyemi@example.com',
      'username': 'temi.adeyemi',
      'display_name': displayName,
      'avatar_url': null,
      'profile_location': <String, String>{'city': 'Lagos', 'country': 'NG'},
      'deletion_state': 'active',
      'measurement_template': 'women',
      'age_band': '18_plus',
      'body_chosen': true,
      'body_step_done': true,
      'roles': <String>['customer', 'designer'],
      'designer': <String, Object?>{'enabled': true},
      'notification_prefs': <String, bool>{},
      'privacy_prefs': <String, bool>{},
      'consent': <Object?>[],
    };

Map<String, Object?> _card(String id) => <String, Object?>{
  'id': id,
  'kind': 'image',
  'designer': <String, Object?>{
    'id': 'des-1',
    'username': 'maisonadaora',
    'display_name': 'Maison Adaora',
    'avatar_url': null,
    'verified': true,
  },
  'caption': 'Look $id',
  'style_tags': <String>['runway'],
  'base_price_cents': 4500000,
  'currency': 'NGN',
  'turnaround_days': 14,
  'media': <Object?>[],
  'like_count': 3,
  'comment_count': 1,
  'liked': false,
  'saved': false,
  'created_at': '2026-12-05T08:00:00Z',
};

/// Counts each request by method and path, answering after [latency].
class _CountingNetwork implements HttpClientAdapter {
  _CountingNetwork({required this.latency, required this.me});

  final Duration latency;
  final Map<String, Object?> me;
  final Map<String, int> counts = <String, int>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final key = '${options.method} ${options.uri.path}';
    counts[key] = (counts[key] ?? 0) + 1;
    await Future<void>.delayed(latency);
    if (options.method != 'GET') return ResponseBody.fromString('', 204);
    final Object body = switch (options.uri.path) {
      '/api/v1/me' => me,
      '/api/v1/capabilities' => <String, Object?>{},
      '/api/v1/inbox/unread' => <String, Object?>{'count': 0},
      '/api/v1/feed' => <String, Object?>{
        'items': <Object?>[_card('p1'), _card('p2')],
        'next_cursor': null,
      },
      _ => <String, Object?>{'items': <Object?>[], 'next_cursor': null},
    };
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Push as Firebase behaves on an iPhone launch: the token it hands out is
/// reported again as a refresh while its registration is on the wire.
class _IosLaunchPush extends PushServiceFake {
  @override
  Future<String?> token() async {
    final token = await super.token();
    if (token != null) {
      Future<void>.delayed(
        const Duration(milliseconds: 20),
        () => rotateToken(token),
      );
    }
    return token;
  }
}

Future<Map<String, int>> _launch(
  WidgetTester tester, {
  required Duration latency,
  required Map<String, Object?> me,
  bool kept = true,
}) async {
  SharedPreferences.setMockInitialValues(<String, Object>{
    'onboarding_seen': true,
  });
  final persistence = InMemoryPersistenceService()..sessionToken = _token;
  if (kept) {
    persistence.keptSession = jsonEncode(<String, String?>{
      'token': sha256.convert(utf8.encode(_token)).toString(),
      'uid': 'acct-1',
      'email': 'temi.adeyemi@example.com',
      'display_name': 'Temitope Adeyemi',
      'photo_url': null,
    });
  }
  final network = _CountingNetwork(latency: latency, me: me);
  await tester.pumpWidget(
    ProviderScope(
      retry: appProviderRetry,
      overrides: [
        ...prodOverrides(
          apiUrl: 'https://api.test',
          platform: TargetPlatform.iOS,
          pushService: _IosLaunchPush(),
          persistenceService: persistence,
        ),
        apiClientProvider.overrideWith(
          (ref) => apiClient(ref)
            ..options.baseUrl = 'https://api.test'
            ..httpClientAdapter = network,
        ),
      ],
      child: const ApparuleApp(),
    ),
  );
  // Ten seconds of launch: the splash, the gates, Home and its first reads.
  for (var i = 0; i < 40; i++) {
    await tester.pump(const Duration(milliseconds: 250));
  }
  return network.counts;
}

/// Each read the signed-in Home makes at launch, once.
const List<String> _launchReads = <String>[
  'GET /api/v1/me',
  'GET /api/v1/capabilities',
  'GET /api/v1/notifications',
  'GET /api/v1/inbox/unread',
  'GET /api/v1/feed',
  'GET /api/v1/stories/tray',
  'GET /api/v1/me/sessions',
  'POST /api/v1/me/devices',
];

void main() {
  for (final latency in const <Duration>[
    Duration(milliseconds: 50),
    Duration(milliseconds: 1500),
  ]) {
    final network = '${latency.inMilliseconds} ms network';

    testWidgets('a relaunch on the kept account reads each resource once '
        '($network)', (tester) async {
      final counts = await _launch(tester, latency: latency, me: _me());
      for (final read in _launchReads) {
        expect(counts[read], 1, reason: '$read in $counts');
      }
      expect(counts.entries.where((call) => call.value > 1), isEmpty);
    });

    testWidgets('a kept account whose name changed is refreshed without '
        'reading anything again ($network)', (tester) async {
      final counts = await _launch(
        tester,
        latency: latency,
        me: _me(displayName: 'Temi A.'),
      );
      for (final read in _launchReads) {
        expect(counts[read], 1, reason: '$read in $counts');
      }
      expect(counts.entries.where((call) => call.value > 1), isEmpty);
    });

    // The first launch after an update: a token but no kept account, so the
    // launch waits on the account before the gates read it.
    testWidgets('a signed-in launch with no kept account reads each '
        'resource once ($network)', (tester) async {
      final counts = await _launch(
        tester,
        latency: latency,
        me: _me(),
        kept: false,
      );
      for (final read in _launchReads) {
        expect(counts[read], 1, reason: '$read in $counts');
      }
      expect(counts.entries.where((call) => call.value > 1), isEmpty);
    });
  }
}
