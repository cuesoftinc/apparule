import 'package:apparule/src/core/ui/adaptive/window_class.dart';

/// How the window frames the current route once it is medium or expanded.
enum AdaptiveFrameKind {
  /// A centred content column of [AdaptiveSpec.column].
  column,

  /// The whole region beside the rail; the screen lays itself out in it
  /// (split panes, the Reels player, cards).
  region,
}

/// How wide a column frame is: the standard column, Discover's wider one or
/// the post detail's two panes.
enum AdaptiveColumn { standard, discover, post }

/// The rail tabs of the iPad frames: seven items in this order.
enum AdaptiveDestination {
  home('/'),
  reels('/reels'),
  messages('/messages'),
  discover('/discover'),
  notifications('/notifications'),
  create(null),
  you('/profile');

  const AdaptiveDestination(this.path);

  /// The tab root, or null for Create (a chooser, not a place).
  final String? path;
}

/// The frame a route gets at one window class, resolved from its path.
class AdaptiveSpec {
  const AdaptiveSpec({
    required this.rail,
    required this.kind,
    required this.active,
    this.column = AdaptiveColumn.standard,
    this.immersive = false,
    this.grey = false,
  });

  final bool rail;
  final AdaptiveFrameKind kind;

  /// The rail item drawn active (null when no item is).
  final AdaptiveDestination? active;

  /// Which width a column frame takes.
  final AdaptiveColumn column;

  /// The route sits on the dark immersive ground (Reels).
  final bool immersive;

  /// The route's own ground is the app's Ground, not the white Surface
  /// (Capture).
  final bool grey;

  /// The compact frame: nothing added around the phone layout.
  static const AdaptiveSpec phone = AdaptiveSpec(
    rail: false,
    kind: AdaptiveFrameKind.region,
    active: null,
  );
}

const List<String> _noRailPrefixes = <String>[
  '/capture',
  '/create',
  '/stories',
  '/live',
  '/signin',
  '/welcome',
  '/onboarding',
  '/request',
  // A held account's only screen: no way into the app, so no rail (the age
  // step's frame, as on the web).
  '/parent-approval',
];

/// New Campaign and Edit Ad are full-screen forms, as Create is.
bool _isAdsForm(String path) =>
    path == '/ads/new' || RegExp(r'^/ads/[^/]+/edit$').hasMatch(path);

bool _under(String path, String prefix) =>
    path == prefix || path.startsWith('$prefix/');

/// Runways, Events, Fashion Weeks, Go Live and the live pages lay
/// themselves out across the region (C84): tile and card grids, a list
/// beside its event or week, the form beside its picture, the clip beside
/// its chat.
bool _isLiveRegion(String path) =>
    _under(path, '/runways') ||
    _under(path, '/events') ||
    _under(path, '/fashion-weeks') ||
    _under(path, '/live');

/// The live viewer and the broadcast play on the immersive ground.
bool _isLiveImmersive(String path) =>
    _under(path, '/live/go/broadcast') ||
    (_under(path, '/live') && !_under(path, '/live/go'));

/// New Event is a full-screen form, as New Campaign is.
bool _isEventForm(String path) => path == '/events/new';

/// The pages of Runways, Events, Fashion Weeks and Go Live draw on the
/// app's Ground on the iPad frames.
bool _onLiveGround(String path) =>
    _under(path, '/runways') ||
    _under(path, '/events') ||
    _under(path, '/fashion-weeks') ||
    (_under(path, '/live/go') && !_under(path, '/live/go/broadcast'));

/// Sign-in and the first-run pages lay themselves out across the whole
/// window (C84): full-bleed media beside or above the copy and the form.
bool _isWholeWindow(String path) =>
    _under(path, '/signin') ||
    _under(path, '/welcome') ||
    _under(path, '/onboarding');

/// Home, Discover and Explore, a post with its comments and Under Review lay
/// themselves out across the region beside the rail (C84): the feed in rows
/// of cards, the full-width photo grid, the media beside or above the
/// details.
bool _isFeedRegion(String path) =>
    path == '/' ||
    _under(path, '/discover') ||
    _under(path, '/explore') ||
    _under(path, '/post') ||
    _under(path, '/under-review');

/// The You pages (profile, follow lists, settings, the vault, earnings,
/// designer onboarding and ads) lay themselves out across the region beside
/// the rail at every iPad width (C84), never in the phone column.
bool _isYouPage(String path) =>
    _under(path, '/profile') ||
    _under(path, '/settings') ||
    _under(path, '/vault') ||
    _under(path, '/earnings') ||
    _under(path, '/designer') ||
    _under(path, '/ads');

/// The creation forms lay themselves out across the whole window (C84):
/// the post's photos, or the Reel's poster, beside or above the fields.
bool _isCreationForm(String path) =>
    path == '/create/post' ||
    path == '/create/reel/details' ||
    path == '/create/reel/posting';

AdaptiveDestination? _destinationOf(
  String path, {
  bool captureResults = false,
}) {
  if (captureResults && _under(path, '/capture')) {
    return AdaptiveDestination.you;
  }
  if (path == '/' || _under(path, '/post')) return AdaptiveDestination.home;
  if (_under(path, '/notifications')) return AdaptiveDestination.notifications;
  if (_under(path, '/reels')) return AdaptiveDestination.reels;
  if (_under(path, '/messages')) return AdaptiveDestination.messages;
  if (_under(path, '/discover') ||
      _under(path, '/explore') ||
      _under(path, '/runways') ||
      _under(path, '/events') ||
      _under(path, '/fashion-weeks')) {
    return AdaptiveDestination.discover;
  }
  if (_under(path, '/profile') ||
      _under(path, '/orders') ||
      _under(path, '/settings') ||
      _under(path, '/vault') ||
      _under(path, '/earnings') ||
      _under(path, '/designer') ||
      _under(path, '/ads')) {
    return AdaptiveDestination.you;
  }
  return null;
}

/// The Orders list beside an order, its thread or its pages, or one of them
/// across the region where two panes do not fit.
bool _isOrdersPanes(String path) =>
    _under(path, '/orders') || path.startsWith('/messages/order/');

/// The order pages draw on the app's Ground, not the white Surface.
bool _onGround(String path) =>
    _under(path, '/orders') ||
    _under(path, '/request') ||
    path.startsWith('/messages/order/');

/// Resolves the frame for [path] in [windowClass]. Compact windows get the
/// phone layout untouched. [captureResults] is the Capture flow showing its
/// measurements: that step is a page of the You tab (rail, then the region
/// or split panes), the camera steps stay full-screen.
AdaptiveSpec adaptiveSpecFor(
  String path,
  WindowClass windowClass, {
  bool captureResults = false,
}) {
  if (windowClass.isCompact) return AdaptiveSpec.phone;
  final results = captureResults && _under(path, '/capture');
  final rail =
      results ||
      !(_noRailPrefixes.any((prefix) => _under(path, prefix)) ||
          _isAdsForm(path) ||
          _isEventForm(path));
  var kind = AdaptiveFrameKind.column;
  var immersive = false;
  if (_under(path, '/reels') ||
      _under(path, '/stories') ||
      _under(path, '/create/story') ||
      path == '/create/reel' ||
      _isLiveImmersive(path)) {
    kind = AdaptiveFrameKind.region;
    immersive = true;
  } else if (_isWholeWindow(path) ||
      _isLiveRegion(path) ||
      _isCreationForm(path)) {
    kind = AdaptiveFrameKind.region;
  } else if (_isFeedRegion(path)) {
    kind = AdaptiveFrameKind.region;
  } else if (_under(path, '/messages')) {
    // Messages, its threads and New Message lay themselves out across the
    // region: the list beside the thread, or one page across it (C84).
    kind = AdaptiveFrameKind.region;
  } else if (_under(path, '/request')) {
    kind = AdaptiveFrameKind.region;
  } else if (_isYouPage(path)) {
    kind = AdaptiveFrameKind.region;
  } else if (path == '/notifications') {
    kind = AdaptiveFrameKind.region;
  } else if (_isOrdersPanes(path)) {
    kind = AdaptiveFrameKind.region;
  } else if (results) {
    // C84: the measurements fill the region beside the rail.
    kind = AdaptiveFrameKind.region;
  } else if (_under(path, '/capture') ||
      path == '/create/reel/posting' ||
      _isAdsForm(path)) {
    // C84: whole-screen pages that draw their own media and panes.
    kind = AdaptiveFrameKind.region;
  }
  return AdaptiveSpec(
    rail: rail,
    kind: kind,
    active: _destinationOf(path, captureResults: results),
    immersive: immersive,
    grey:
        (_under(path, '/capture') && !results) ||
        path == '/create/reel/posting' ||
        _isAdsForm(path) ||
        _onGround(path) ||
        _onLiveGround(path),
  );
}
