import 'dart:typed_data';

import 'package:apparule/src/app/prod_overrides.dart';
import 'package:apparule/src/core/data/api_client.dart';
import 'package:apparule/src/features/ads/data/ads_repository.dart';
import 'package:apparule/src/features/auth/data/age_consent_repository.dart';
import 'package:apparule/src/features/auth/data/auth_repository.dart';
import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/earnings/data/earnings_repository.dart';
import 'package:apparule/src/features/feed/data/feed_repository.dart';
import 'package:apparule/src/features/feed/data/media_picker_service.dart';
import 'package:apparule/src/features/feed/data/post_repository.dart';
import 'package:apparule/src/features/live_events/data/broadcast_service.dart';
import 'package:apparule/src/features/live_events/data/live_repository.dart';
import 'package:apparule/src/features/measurements/data/camera_service.dart';
import 'package:apparule/src/features/measurements/data/measurement_repository.dart';
import 'package:apparule/src/features/messaging/data/conversation_repository.dart';
import 'package:apparule/src/features/orders/data/order_repository.dart';
import 'package:apparule/src/features/profile/data/notification_repository.dart';
import 'package:apparule/src/features/profile/data/profile_repository.dart';
import 'package:apparule/src/features/reels/data/reel_repository.dart';
import 'package:apparule/src/features/safety/data/safety_repository.dart';
import 'package:apparule/src/features/stories/data/story_repository.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show TargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../../tool/store/prod_env_policy.dart';

// A store build (the prod entrypoint with tool/store/prod_env_policy.dart's
// env) runs every repository and device seam on the real implementation.

/// Answers every request with buy_promotion false and records it.
class _Recorder implements HttpClientAdapter {
  _Recorder(this._seen);

  final void Function(RequestOptions options) _seen;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    _seen(options);
    return ResponseBody.fromString(
      '{"buy_promotion":false}',
      200,
      headers: <String, List<String>>{
        Headers.contentTypeHeader: <String>[Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Map<String, String> seams(List<Override> overrides) {
    final container = ProviderContainer(
      overrides: [apiClientProvider.overrideWithValue(Dio()), ...overrides],
    );
    addTearDown(container.dispose);
    final read = <String, Object>{
      'auth': container.read(authRepositoryProvider),
      'ageConsent': container.read(ageConsentRepositoryProvider),
      'posts': container.read(postRepositoryProvider),
      'measurements': container.read(measurementRepositoryProvider),
      'orders': container.read(orderRepositoryProvider),
      'notifications': container.read(notificationRepositoryProvider),
      'profile': container.read(profileRepositoryProvider),
      'earnings': container.read(earningsRepositoryProvider),
      'stories': container.read(storyRepositoryProvider),
      'reels': container.read(reelRepositoryProvider),
      'ads': container.read(adsRepositoryProvider),
      'feed': container.read(feedRepositoryProvider),
      'messages': container.read(conversationRepositoryProvider),
      'live': container.read(liveRepositoryProvider),
      'events': container.read(eventRepositoryProvider),
      'safety': container.read(safetyRepositoryProvider),
      'camera': container.read(cameraServiceProvider),
      'broadcast': container.read(broadcastServiceProvider),
      'picker': container.read(mediaPickerServiceProvider),
    };
    return read.map((k, v) => MapEntry(k, v.runtimeType.toString()));
  }

  bool sample(String type) =>
      type.contains('Fake') ||
      type.contains('States') ||
      type.contains('Proof') ||
      type.contains('Files');

  test('a store build reads no fake, state or sample seam', () {
    final types = seams(prodOverrides(apiUrl: storeApiUrl));
    expect(types, hasLength(19));
    expect(
      types.entries.where((e) => sample(e.value)).map((e) => e.key),
      isEmpty,
      reason: '$types',
    );
  });

  test(
    'a store build names its store when it reads the capabilities',
    () async {
      for (final (platform, store) in <(TargetPlatform, String)>[
        (TargetPlatform.iOS, 'app_store'),
        (TargetPlatform.android, 'play'),
      ]) {
        final sent = <Object?>[];
        final dio = Dio()
          ..httpClientAdapter = _Recorder((options) {
            sent.add(options.headers[storeHeader]);
          });
        final container = ProviderContainer(
          overrides: [
            apiClientProvider.overrideWithValue(dio),
            ...prodOverrides(apiUrl: storeApiUrl, platform: platform),
          ],
        );
        addTearDown(container.dispose);
        final report = await container
            .read(capabilitiesSourceProvider)!
            .fetch();
        expect(sent, <Object?>[store], reason: '$platform');
        expect(report.buyPromotion, isFalse, reason: '$platform');
      }
    },
  );

  test(
    'a store build names its store when it reads its notifications',
    () async {
      for (final (platform, store) in <(TargetPlatform, String)>[
        (TargetPlatform.iOS, 'app_store'),
        (TargetPlatform.android, 'play'),
      ]) {
        final sent = <String, Object?>{};
        final dio = Dio()
          ..httpClientAdapter = _Recorder((options) {
            sent[options.path] = options.headers[storeHeader];
          });
        final container = ProviderContainer(
          overrides: [
            apiClientProvider.overrideWithValue(dio),
            ...prodOverrides(apiUrl: storeApiUrl, platform: platform),
          ],
        );
        addTearDown(container.dispose);
        await container
            .read(notificationRepositoryProvider)
            .notificationsPage();
        expect(sent, <String, Object?>{
          '/api/v1/notifications': store,
        }, reason: '$platform');
      }
    },
  );

  test('the guard sees a fake when the API is unset', () {
    final types = seams(prodOverrides(apiUrl: ''));
    expect(types.values.where(sample), isNotEmpty);
  });

  test(
    'each refused switch brings a fake back, so the env check must hold',
    () {
      for (final (social, capture) in [
        ('true', ''),
        ('', 'files'),
        ('', 'sample'),
      ]) {
        final types = seams(
          prodOverrides(
            apiUrl: storeApiUrl,
            socialFake: social,
            capturePhotos: capture,
          ),
        );
        expect(
          types.values.where(sample),
          isNotEmpty,
          reason: '$social $capture',
        );
        expect(appDefines['SOCIAL_FAKE'], StoreDefine.refused);
        expect(appDefines['CAPTURE_PHOTOS'], StoreDefine.refused);
      }
    },
  );
}
