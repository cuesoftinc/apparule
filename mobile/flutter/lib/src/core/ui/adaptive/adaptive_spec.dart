import 'package:apparule/src/core/ui/adaptive/window_class.dart';

/// The rail items of the iPad frames, in this order (R26): the five tabs of
/// the phone bar, then Messages, Notifications and Create, which the phone
/// reaches from the top of Home.
enum AdaptiveDestination {
  home('/'),
  discover('/discover'),
  measure('/measure'),
  reels('/reels'),
  messages('/messages'),
  notifications('/notifications'),
  create(null),
  you('/profile');

  const AdaptiveDestination(this.path);

  /// The tab root, or null for Create (a chooser, not a place).
  final String? path;
}

/// The frame a route gets at one window class, resolved from its path.
/// Every route takes the whole region beside the rail (or the whole window
/// with no rail) and lays itself out in it, never a phone column (C84).
class AdaptiveSpec {
  const AdaptiveSpec({
    required this.rail,
    required this.active,
    this.immersive = false,
    this.grey = false,
  });

  final bool rail;

  /// The rail item drawn active (null when no item is).
  final AdaptiveDestination? active;

  /// The route sits on the dark immersive ground (Reels).
  final bool immersive;

  /// The route's own ground is the app's Ground, not the white Surface
  /// (Capture).
  final bool grey;

  /// The compact frame: nothing added around the phone layout.
  static const AdaptiveSpec phone = AdaptiveSpec(rail: false, active: null);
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

/// The live viewer and the broadcast play on the immersive ground.
bool _isLiveImmersive(String path) =>
    _under(path, '/live/go/broadcast') ||
    (_under(path, '/live') && !_under(path, '/live/go'));

/// New Event is a full-screen form, as New Campaign is.
bool _isEventForm(String path) => path == '/events/new';

/// The pages built on `LivePage` (Runways, Events, Fashion Weeks, Go Live,
/// tickets, invites, Models, Bookings, Press, Wholesale) draw on the app's
/// Ground on the iPad frames, so the strip under the rail is the Ground too.
bool _onLiveGround(String path) =>
    const <String>[
      '/tickets',
      '/event-invites',
      '/models',
      '/bookings',
      '/press',
      '/press-profile',
      '/press-kit',
      '/staff',
      '/wholesale',
      '/buyer',
    ].any((prefix) => _under(path, prefix)) ||
    _under(path, '/runways') ||
    _under(path, '/events') ||
    _under(path, '/fashion-weeks') ||
    (_under(path, '/live/go') && !_under(path, '/live/go/broadcast'));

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
  if (_under(path, '/measure')) return AdaptiveDestination.measure;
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
      _under(path, '/studio') ||
      _under(path, '/earnings') ||
      _under(path, '/designer') ||
      _under(path, '/ads')) {
    return AdaptiveDestination.you;
  }
  return null;
}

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
  final immersive =
      _under(path, '/reels') ||
      _under(path, '/stories') ||
      _under(path, '/create/story') ||
      path == '/create/reel' ||
      _isLiveImmersive(path);
  return AdaptiveSpec(
    rail: rail,
    active: _destinationOf(path, captureResults: results),
    immersive: immersive,
    grey:
        _under(path, '/measure') ||
        (_under(path, '/capture') && !results) ||
        path == '/create/reel/posting' ||
        _isAdsForm(path) ||
        _onGround(path) ||
        _onLiveGround(path),
  );
}
