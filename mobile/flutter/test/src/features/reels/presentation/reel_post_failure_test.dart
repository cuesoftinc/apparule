import 'dart:typed_data';

import 'package:apparule/src/core/sample/sample_viewer.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/reels/data/media_upload.dart';
import 'package:apparule/src/features/reels/data/reel_repository_api.dart';
import 'package:apparule/src/features/reels/presentation/reel_creator_state.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../helpers/boot_app.dart';
import '../../../../helpers/recording_dio.dart';

const String _sentence =
    'This doesn’t look like fashion. Post a photo or video of clothing.';

/// A Reel the gate refuses as not fashion, through the real upload path: the
/// ticket, then the upload service's 422 envelope.
ReelRepositoryApi _refusing() {
  final api = RecordingDio((o, _) {
    if (o.path == '/api/v1/media/tickets') {
      return jsonReply(201, <String, Object?>{
        'id': 'b1',
        'upload': <String, Object?>{
          'ticket': 't',
          'url': 'https://u.example.com/x',
        },
      });
    }
    return jsonReply(404, <String, Object?>{});
  });
  // The upload service: the photo's bytes are not text, so they are not read.
  final uploads = Dio()..httpClientAdapter = _Refuses();
  return ReelRepositoryApi(
    dio: api.dio,
    uploader: MediaUploader(
      api.dio,
      pollEvery: Duration.zero,
      uploadDio: uploads,
    ),
  );
}

class _Refuses implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    await requestStream?.drain<void>();
    return jsonReply(422, <String, Object?>{
      'error': <String, Object?>{
        'code': 'refused_not_fashion',
        'message': _sentence,
        'details': <String, Object?>{'outcome': 'refused_not_fashion'},
      },
    });
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  testWidgets('a Reel refused as not fashion shows the gate sentence, no '
      'offline note and no Try Again', (tester) async {
    await pumpBootedApp(
      tester,
      reducedMotion: true,
      authRepository: AuthRepositoryFake(
        initialSession: AuthRepositoryFake.seedSession,
      ),
      reelRepository: _refusing(),
      viewerPersona: ViewerPersona.designer,
      preferences: <String, Object>{'capture_guide_seen': true},
    );
    ProviderScope.containerOf(
      tester.element(find.byType(MaterialApp).first),
    ).read(reelDraftProvider.notifier).draft = const ReelDraft(
      poster: 'assets/seed/dev/social/looks/ifeoma-studio-day.jpg',
      caption: 'Studio day',
    );
    routerOf(tester).go('/create/reel/posting');
    for (var i = 0; i < 8; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text(_sentence), findsOneWidget);
    expect(find.textContaining('back online'), findsNothing);
    expect(find.text('Try Again'), findsNothing);
    expect(find.text('Choose Another'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
