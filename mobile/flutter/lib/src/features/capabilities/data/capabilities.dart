import 'dart:async';
import 'dart:convert';

import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/core/utils/clock.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  buyPromotion('buy_promotion'),

  /// A look's draped render on Try On.
  tryOnRender('try_on_render'),

  /// The rendered views (and live model) of a person's own body.
  bodyViews('body_views');

  const Capability(this.wire);

  final String wire;

  /// Whether a screen reads this part as off until the server has said yes
  /// this session, even where it only shows something: a purchase is never
  /// offered on a cached, missing or unread answer.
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

/// Which optional parts the server runs. Of the parts every server had from
/// the start, only one it says is off (`false`) is off and a missing key
/// reads as on; the renders ([tryOnRender], [bodyViews]) and buying
/// promotion ([buyPromotion]) are on only where the server says `true`, since
/// a server that predates them serves none.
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
    this.postsSnapshot = false,
    this.tryOnRender = true,
    this.bodyViews = true,
  });

  factory Capabilities.fromJson(Map<String, dynamic> json) => Capabilities(
    uploadsImages: json['uploads_images'] != false,
    uploadsVideo: json['uploads_video'] != false,
    reels: json['reels'] != false,
    live: json['live'] != false,
    adsMedia: json['ads_media'] != false,
    realtime: json['realtime'] != false,
    buyPromotion: json['buy_promotion'] == true,
    postsSnapshot: json['posts_snapshot'] == true,
    tryOnRender: json['try_on_render'] == true,
    bodyViews: json['body_views'] == true,
  );

  /// Every part on: the fakes and tests.
  static const Capabilities all = Capabilities();

  /// `posts_snapshot`: a new post may carry the vault's measurement snapshot
  /// (docs/pages.md C15, D95). Unlike the parts above it is on only where the
  /// server says `true`; a report that leaves it out (every server today)
  /// takes none.
  final bool postsSnapshot;

  final bool uploadsImages;
  final bool uploadsVideo;
  final bool reels;
  final bool live;
  final bool adsMedia;
  final bool realtime;
  final bool buyPromotion;
  final bool tryOnRender;
  final bool bodyViews;

  Map<String, bool> toJson() => <String, bool>{
    for (final capability in Capability.values)
      capability.wire: has(capability),
    'posts_snapshot': postsSnapshot,
  };

  bool has(Capability capability) => switch (capability) {
    Capability.uploadsImages => uploadsImages,
    Capability.uploadsVideo => uploadsVideo,
    Capability.reels => reels,
    Capability.live => live,
    Capability.adsMedia => adsMedia,
    Capability.realtime => realtime,
    Capability.buyPromotion => buyPromotion,
    Capability.tryOnRender => tryOnRender,
    Capability.bodyViews => bodyViews,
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
      other.buyPromotion == buyPromotion &&
      other.postsSnapshot == postsSnapshot &&
      other.tryOnRender == tryOnRender &&
      other.bodyViews == bodyViews;

  @override
  int get hashCode => Object.hash(
    uploadsImages,
    uploadsVideo,
    reels,
    live,
    adsMedia,
    realtime,
    buyPromotion,
    postsSnapshot,
    tryOnRender,
    bodyViews,
  );
}

/// What the app knows about the deployment's parts, and how a screen asks.
///
/// Reading what already exists (the Reels tab, a live viewer, the LIVE ring,
/// a profile's Reels) fails open: it follows the last answer, this session's
/// or the one cached from an earlier run, and shows the part while nothing is
/// known at all. Making something new (a Reel, Go Live, a post, a story, an
/// ad) fails closed: it is offered only once the server has answered this
/// session that the part is on.
@immutable
class CapabilityReport {
  const CapabilityReport({
    this.known,
    this.confirmed = false,
    this.settled = false,
  });

  /// The fakes, tests and a build with no API: every part on and answered,
  /// the snapshot toggle included (D95: the dev flavor keeps it).
  static const CapabilityReport everything = CapabilityReport(
    known: Capabilities(postsSnapshot: true),
    confirmed: true,
    settled: true,
  );

  /// The last answer: this session's, or the cached one from an earlier run.
  final Capabilities? known;

  /// The server answered this session.
  final bool confirmed;

  /// At least one read finished, answered or failed.
  final bool settled;

  /// Whether a screen shows what exists of [capability] (fails open, except
  /// a part that [Capability.failsClosed], which reads as [allows]).
  bool shows(Capability capability) => capability.failsClosed
      ? allows(capability)
      : known?.has(capability) ?? true;

  /// Whether a screen offers to make something new with [capability]
  /// (fails closed).
  bool allows(Capability capability) =>
      confirmed && (known?.has(capability) ?? false);

  /// Whether the composer offers, and sends, the measurement snapshot
  /// (fails closed, as [allows]).
  bool get allowsPostsSnapshot => confirmed && (known?.postsSnapshot ?? false);

  @override
  bool operator ==(Object other) =>
      other is CapabilityReport &&
      other.known == known &&
      other.confirmed == confirmed &&
      other.settled == settled;

  @override
  int get hashCode => Object.hash(known, confirmed, settled);
}

/// Where the report comes from: the server, with the last answer kept on the
/// device so a relaunch opens on it.
abstract interface class CapabilitiesSource {
  /// The server's answer; throws when it cannot be read.
  Future<Capabilities> fetch();

  /// The answer kept from an earlier run, or null.
  Future<Capabilities?> readCached();

  Future<void> writeCached(Capabilities capabilities);

  /// How often the report is read again while the app is open.
  Duration get refreshEvery;
}

/// The source of the report; null (the fakes, tests) means every part on.
/// `API_URL` runs swap in [ApiCapabilitiesSource] (di.dart).
final Provider<CapabilitiesSource?> capabilitiesSourceProvider =
    Provider<CapabilitiesSource?>((ref) => null);

/// THE capabilities every screen reads (one provider, read once at start and
/// refreshed): the cached answer at once, the server's as soon as it lands,
/// again every [CapabilitiesSource.refreshEvery] and on every return to the
/// app, so a part the server turns on appears without a new release.
final NotifierProvider<CapabilitiesController, CapabilityReport>
capabilitiesProvider =
    NotifierProvider<CapabilitiesController, CapabilityReport>(
      CapabilitiesController.new,
    );

class CapabilitiesController extends Notifier<CapabilityReport> {
  /// A return to the app reads again only once the last answer is this old
  /// (the server caches it for a minute).
  static const Duration resumeAfter = Duration(minutes: 1);

  CapabilitiesSource? _source;
  DateTime? _answeredAt;
  Future<void>? _inFlight;

  @override
  CapabilityReport build() {
    final source = ref.watch(capabilitiesSourceProvider);
    _source = source;
    if (source == null) return CapabilityReport.everything;
    final timer = Timer.periodic(
      source.refreshEvery,
      (_) => unawaited(refresh()),
    );
    final lifecycle = AppLifecycleListener(onResume: _onResume);
    ref.onDispose(() {
      timer.cancel();
      lifecycle.dispose();
    });
    unawaited(_start(source));
    return const CapabilityReport();
  }

  Future<void> _start(CapabilitiesSource source) async {
    try {
      final cached = await source.readCached();
      if (cached != null && ref.mounted && !state.confirmed) {
        state = CapabilityReport(known: cached, settled: state.settled);
      }
    } on Object {
      // No cache: the first answer comes from the server.
    }
    if (ref.mounted) await refresh();
  }

  void _onResume() {
    final at = _answeredAt;
    if (at == null || ref.read(clockProvider)().difference(at) >= resumeAfter) {
      unawaited(refresh());
    }
  }

  /// Reads the server again; a failed read keeps what is known.
  Future<void> refresh() =>
      _inFlight ??= _read().whenComplete(() => _inFlight = null);

  Future<void> _read() async {
    final source = _source;
    if (source == null) return;
    try {
      final fresh = await source.fetch();
      if (!ref.mounted) return;
      _answeredAt = ref.read(clockProvider)();
      state = CapabilityReport(known: fresh, confirmed: true, settled: true);
      try {
        await source.writeCached(fresh);
      } on Object {
        // The cache is a convenience; the answer already holds.
      }
    } on Object {
      if (!ref.mounted) return;
      state = CapabilityReport(
        known: state.known,
        confirmed: state.confirmed,
        settled: true,
      );
    }
  }
}

/// The server's report, with the last answer kept in shared preferences.
/// A store build names its [store] on every read.
class ApiCapabilitiesSource implements CapabilitiesSource {
  ApiCapabilitiesSource(
    this._dio, {
    this.store,
    this.refreshEvery = const Duration(minutes: 5),
  });

  static const String _cacheKey = 'capabilities_report';

  final Dio _dio;

  /// The app store of a store build (`storeFor`); null everywhere else.
  final String? store;

  @override
  final Duration refreshEvery;

  @override
  Future<Capabilities> fetch() => fetchCapabilities(_dio, store: store);

  @override
  Future<Capabilities?> readCached() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_cacheKey);
    if (raw == null) return null;
    final json = jsonDecode(raw);
    return json is Map<String, dynamic> ? Capabilities.fromJson(json) : null;
  }

  @override
  Future<void> writeCached(Capabilities capabilities) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_cacheKey, jsonEncode(capabilities.toJson()));
  }
}

/// Asks `GET /api/v1/capabilities` (public, booleans only) which parts the
/// server runs, naming [store] when this is a store build; throws when the
/// report cannot be read, so the caller keeps what it knew. A part that is
/// off still answers `503 capability_unavailable`, which
/// [isCapabilityUnavailable] recognises.
Future<Capabilities> fetchCapabilities(Dio dio, {String? store}) async {
  final response = await dio.get<Map<String, dynamic>>(
    '/api/v1/capabilities',
    options: store == null
        ? null
        : Options(headers: <String, String>{storeHeader: store}),
  );
  final data = response.data;
  if (data == null) {
    throw const FormatException('the capabilities report was empty');
  }
  return Capabilities.fromJson(data);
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

/// Whether a screen shows what exists of one part ([CapabilityReport.shows]);
/// its readers rebuild only when that answer changes.
// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final capabilityShownProvider = Provider.family<bool, Capability>(
  (ref, capability) => ref.watch(capabilitiesProvider).shows(capability),
);

/// Whether a screen offers to make something new with one part
/// ([CapabilityReport.allows]).
// A family provider has no writable declared type.
// ignore: specify_nonobvious_property_types
final capabilityAllowedProvider = Provider.family<bool, Capability>(
  (ref, capability) => ref.watch(capabilitiesProvider).allows(capability),
);

/// How a widget asks: [capabilityOn] to show what exists, [capabilityAllows]
/// to offer making something new.
extension CapabilityRef on WidgetRef {
  bool capabilityOn(Capability capability) =>
      watch(capabilityShownProvider(capability));

  bool capabilityAllows(Capability capability) =>
      watch(capabilityAllowedProvider(capability));
}
