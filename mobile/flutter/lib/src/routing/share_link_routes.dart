import 'package:apparule/src/features/capabilities/data/capabilities.dart';
import 'package:apparule/src/features/capabilities/presentation/capability_gate.dart';
import 'package:apparule/src/features/reels/presentation/reels_screen.dart';
import 'package:apparule/src/features/shop/presentation/shop_connect_screen.dart';
import 'package:go_router/go_router.dart';

/// The shared links (R32): `/p/{id}`, `/reels/{id}`, `/u/{username}` and
/// `/e/{id}` open the screen they name; `/stories/{username}` and the
/// profile path are routes of their own. Declared after the typed routes.
final List<RouteBase> shareLinkRoutes = <RouteBase>[
  GoRoute(path: '/designer/shop', builder: (_, _) => const ShopConnectScreen()),
  GoRoute(
    path: '/p/:id',
    redirect: (_, state) => '/post/${state.pathParameters['id']}',
  ),
  GoRoute(
    path: '/u/:username',
    redirect: (_, state) => '/profile/${state.pathParameters['username']}',
  ),
  GoRoute(
    path: '/e/:id',
    redirect: (_, state) => '/events/${state.pathParameters['id']}',
  ),
  GoRoute(
    path: '/reels/:id',
    builder: (_, state) => CapabilityGate(
      capability: Capability.reels,
      surface: CapabilitySurface.tab,
      child: ReelsScreen(
        initialReelId: state.pathParameters['id'],
        standalone: true,
      ),
    ),
  ),
];

/// Whether [path] is one of the shared links, which a signed-out visitor
/// returns to after signing in.
bool isShareLinkPath(String path) => const <String>[
  '/p/',
  '/u/',
  '/e/',
  '/reels/',
  '/stories/',
].any((prefix) => path.startsWith(prefix) && path.length > prefix.length);

/// The location of one Reel, for a tile or a card that opens it.
String reelLocation(String id) => '/reels/$id';
