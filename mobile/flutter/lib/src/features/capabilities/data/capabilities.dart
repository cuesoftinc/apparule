import 'package:apparule/src/core/data/api_errors.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// An optional part of the platform that a deployment may leave out; the wire
/// names are the keys of `GET /api/v1/capabilities`.
enum Capability {
  uploadsImages('uploads_images'),
  uploadsVideo('uploads_video'),
  reels('reels'),
  live('live'),
  adsMedia('ads_media'),
  realtime('realtime'),

  /// Buying a boost or a campaign. An app store requires its own billing for
  /// a digital feature bought in an app, so a store build sends its store
  /// ([storeHeader]) and the server says whether that store may sell it.
  buyPromotion('buy_promotion');

  const Capability(this.wire);

  final String wire;

  /// Whether an unknown state (loading, unreachable, a missing key) reads as
  /// off: a purchase is never offered until the server has said yes.
  bool get failsClosed => this == Capability.buyPromotion;
}

/// The header a store build names its store in on `GET /api/v1/capabilities`.
const String storeHeader = 'X-Apparule-Store';

/// The store a release build is published through: `app_store` on iPhone and
/// iPad, `play` on Android, null elsewhere.
String? storeFor(TargetPlatform platform) => switch (platform) {
  TargetPlatform.iOS => 'app_store',
  TargetPlatform.android => 'play',
  _ => null,
};

/// Which optional parts the server runs. Only a part the server says is off
/// (`false`) is off and a missing key reads as on, except buying promotion,
/// which is on only when the server says `true`.
@immutable
class Capabilities {
  const Capabilities({
    this.uploadsImages = true,
    this.uploadsVideo = true,
    this.reels = true,
    this.live = true,
    this.adsMedia = true,
    this.realtime = true,
    this.buyPromotion = true,
  });

  factory Capabilities.fromJson(Map<String, dynamic> json) => Capabilities(
    uploadsImages: json['uploads_images'] != false,
    uploadsVideo: json['uploads_video'] != false,
    reels: json['reels'] != false,
    live: json['live'] != false,
    adsMedia: json['ads_media'] != false,
    realtime: json['realtime'] != false,
    buyPromotion: json['buy_promotion'] == true,
  );

  /// Every part on: the fakes, an unreachable server (the typed
  /// `capability_unavailable` error still guards each call) and tests.
  static const Capabilities all = Capabilities();

  /// What a client assumes when the server cannot be read: every part on but
  /// buying promotion.
  static const Capabilities unreachable = Capabilities(buyPromotion: false);

  final bool uploadsImages;
  final bool uploadsVideo;
  final bool reels;
  final bool live;
  final bool adsMedia;
  final bool realtime;
  final bool buyPromotion;

  bool has(Capability capability) => switch (capability) {
    Capability.uploadsImages => uploadsImages,
    Capability.uploadsVideo => uploadsVideo,
    Capability.reels => reels,
    Capability.live => live,
    Capability.adsMedia => adsMedia,
    Capability.realtime => realtime,
    Capability.buyPromotion => buyPromotion,
  };

  @override
  bool operator ==(Object other) =>
      other is Capabilities &&
      other.uploadsImages == uploadsImages &&
      other.uploadsVideo == uploadsVideo &&
      other.reels == reels &&
      other.live == live &&
      other.adsMedia == adsMedia &&
      other.realtime == realtime &&
      other.buyPromotion == buyPromotion;

  @override
  int get hashCode => Object.hash(
    uploadsImages,
    uploadsVideo,
    reels,
    live,
    adsMedia,
    realtime,
    buyPromotion,
  );
}

/// The capabilities the screens read; the default is every part on (the
/// fakes), and `API_URL` runs swap in [fetchCapabilities] (di.dart).
final FutureProvider<Capabilities> capabilitiesProvider =
    FutureProvider<Capabilities>((ref) async => Capabilities.all);

/// Asks `GET /api/v1/capabilities` (public, booleans only) which parts the
/// server runs, naming [store] when this is a store build. A server that
/// cannot be read leaves every part on but buying promotion: nothing
/// disappears on a flaky connection, a part that is off still answers
/// `503 capability_unavailable`, which [isCapabilityUnavailable] recognises,
/// and no purchase is offered that the server has not allowed.
Future<Capabilities> fetchCapabilities(Dio dio, {String? store}) async {
  try {
    final response = await dio.get<Map<String, dynamic>>(
      '/api/v1/capabilities',
      options: store == null
          ? null
          : Options(headers: <String, String>{storeHeader: store}),
    );
    final data = response.data;
    return data == null
        ? Capabilities.unreachable
        : Capabilities.fromJson(data);
  } on DioException {
    return Capabilities.unreachable;
  }
}

/// True when [error] is the typed refusal of a part the deployment does not
/// run: `503 capability_unavailable`, optionally for one [capability].
bool isCapabilityUnavailable(Object error, [Capability? capability]) {
  if (apiErrorCode(error) != 'capability_unavailable') return false;
  if (capability == null) return true;
  final body = error is DioException ? error.response?.data : null;
  if (body is Map && body['error'] is Map) {
    final details = (body['error'] as Map)['details'];
    return details is Map && details['capability'] == capability.wire;
  }
  return false;
}

/// Whether `capability` is on; unknown (loading, unreachable) reads as on,
/// except for a capability that [Capability.failsClosed].
extension CapabilityRef on WidgetRef {
  bool capabilityOn(Capability capability) =>
      watch(capabilitiesProvider).value?.has(capability) ??
      !capability.failsClosed;
}
