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
  realtime('realtime');

  const Capability(this.wire);

  final String wire;
}

/// Whether a new post may carry the vault's measurement snapshot
/// (docs/pages.md C15): only a report that answers `posts_snapshot: true`
/// says yes, and nothing is offered while the report is loading or could not
/// be read. The fakes take one; `API_URL` runs read [capabilitiesProvider]
/// through [postsSnapshotAllowed] (di.dart).
final Provider<bool> postsSnapshotAllowedProvider = Provider<bool>(
  (ref) => true,
);

/// The answer of [postsSnapshotAllowedProvider] for a run that reads the
/// server's report.
bool postsSnapshotAllowed(AsyncValue<Capabilities> report) =>
    report.value?.postsSnapshot ?? false;

/// Which optional parts the server runs. Only a part the server says is off
/// (`false`) is off; a missing key reads as on.
@immutable
class Capabilities {
  const Capabilities({
    this.uploadsImages = true,
    this.uploadsVideo = true,
    this.reels = true,
    this.live = true,
    this.adsMedia = true,
    this.realtime = true,
    this.postsSnapshot = false,
  });

  factory Capabilities.fromJson(Map<String, dynamic> json) => Capabilities(
    uploadsImages: json['uploads_images'] != false,
    uploadsVideo: json['uploads_video'] != false,
    reels: json['reels'] != false,
    live: json['live'] != false,
    adsMedia: json['ads_media'] != false,
    realtime: json['realtime'] != false,
    postsSnapshot: json['posts_snapshot'] == true,
  );

  /// Every part on: the fakes, an unreachable server (the typed
  /// `capability_unavailable` error still guards each call) and tests.
  static const Capabilities all = Capabilities();

  /// `posts_snapshot`: a post may carry a measurement snapshot. Unlike the
  /// parts above it is on only where the server says `true`; a report that
  /// leaves it out (every server today) takes none.
  final bool postsSnapshot;

  final bool uploadsImages;
  final bool uploadsVideo;
  final bool reels;
  final bool live;
  final bool adsMedia;
  final bool realtime;

  bool has(Capability capability) => switch (capability) {
    Capability.uploadsImages => uploadsImages,
    Capability.uploadsVideo => uploadsVideo,
    Capability.reels => reels,
    Capability.live => live,
    Capability.adsMedia => adsMedia,
    Capability.realtime => realtime,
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
      other.postsSnapshot == postsSnapshot;

  @override
  int get hashCode => Object.hash(
    uploadsImages,
    uploadsVideo,
    reels,
    live,
    adsMedia,
    realtime,
    postsSnapshot,
  );
}

/// The capabilities the screens read; the default is every part on (the
/// fakes), and `API_URL` runs swap in [fetchCapabilities] (di.dart).
final FutureProvider<Capabilities> capabilitiesProvider =
    FutureProvider<Capabilities>((ref) async => Capabilities.all);

/// Asks `GET /api/v1/capabilities` (public, booleans only) which parts the
/// server runs. A server that cannot be read leaves every part on: nothing
/// disappears on a flaky connection, and a part that is off still answers
/// `503 capability_unavailable`, which [isCapabilityUnavailable] recognises.
Future<Capabilities> fetchCapabilities(Dio dio) async {
  try {
    final response = await dio.get<Map<String, dynamic>>(
      '/api/v1/capabilities',
    );
    final data = response.data;
    return data == null ? Capabilities.all : Capabilities.fromJson(data);
  } on DioException {
    return Capabilities.all;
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

/// Whether `capability` is on; unknown (loading, unreachable) reads as on.
extension CapabilityRef on WidgetRef {
  bool capabilityOn(Capability capability) =>
      watch(capabilitiesProvider).value?.has(capability) ?? true;
}
