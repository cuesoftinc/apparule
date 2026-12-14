/// How a route treats the tab bar.
///
/// The tab bar shows only on the five tab roots (Home, Discover, Measure,
/// Reels, You). Every other page is internal: it is declared outside the
/// StatefulShellRoute, so it is pushed on the root navigator above the shell
/// and covers the bar, and the iOS swipe and the Android predictive back
/// reveal the tab it was opened from, its state kept.
enum RouteChrome {
  /// A tab root: a branch of the tab shell, under the tab bar.
  tabRoot,

  /// Any other page: above the shell, with no tab bar.
  internal,

  /// A sheet over the page it opens from (a non-opaque route): that page
  /// shows dimmed beneath it, its tab bar too when it is a tab root, but the
  /// sheet's barrier takes every tap, so the bar cannot be used.
  sheet,

  /// A path that only redirects; it draws nothing of its own.
  redirect,
}

/// Every route's full path pattern and how it treats the tab bar. A new route
/// must be added here: `route_chrome_test.dart` walks the route table and
/// fails on a route missing from this map, on a tab root outside the shell
/// and on an internal route inside it.
const Map<String, RouteChrome> routeChrome = <String, RouteChrome>{
  // The tab roots, one per branch.
  '/': RouteChrome.tabRoot,
  '/discover': RouteChrome.tabRoot,
  '/measure': RouteChrome.tabRoot,
  '/reels': RouteChrome.tabRoot,
  '/profile': RouteChrome.tabRoot,
  // Redirects.
  '/explore': RouteChrome.redirect,
  '/p/:id': RouteChrome.redirect,
  '/u/:username': RouteChrome.redirect,
  '/e/:id': RouteChrome.redirect,
  // Sign-in and the steps before the app.
  '/signin': RouteChrome.internal,
  '/signin/code': RouteChrome.internal,
  '/onboarding/age': RouteChrome.internal,
  '/onboarding/body': RouteChrome.internal,
  '/welcome': RouteChrome.internal,
  '/parent-approval': RouteChrome.internal,
  // Home: Notifications and Messages.
  '/notifications': RouteChrome.internal,
  '/messages': RouteChrome.internal,
  '/messages/new': RouteChrome.internal,
  '/messages/order/:orderId': RouteChrome.internal,
  '/messages/:id': RouteChrome.internal,
  // Posts, stories, reels and the create flows.
  '/post/:id': RouteChrome.internal,
  '/post/:id/comments': RouteChrome.sheet,
  '/request/:postId': RouteChrome.internal,
  '/try-on/:postId': RouteChrome.internal,
  '/create/post': RouteChrome.internal,
  '/create/story': RouteChrome.internal,
  '/create/reel': RouteChrome.internal,
  '/create/reel/details': RouteChrome.internal,
  '/create/reel/posting': RouteChrome.internal,
  '/stories/own': RouteChrome.internal,
  '/stories/:username': RouteChrome.internal,
  '/reels/:id': RouteChrome.internal,
  '/designer/sketch': RouteChrome.internal,
  '/designer/shop': RouteChrome.internal,
  // Measure.
  '/capture': RouteChrome.internal,
  '/capture/guide': RouteChrome.internal,
  '/capture/manual': RouteChrome.internal,
  '/vault': RouteChrome.internal,
  // You: profiles, Orders, Settings and the Studio.
  '/profile/edit': RouteChrome.internal,
  '/profile/:username': RouteChrome.internal,
  '/profile/:username/followers': RouteChrome.internal,
  '/profile/:username/following': RouteChrome.internal,
  '/orders': RouteChrome.internal,
  '/orders/:id': RouteChrome.internal,
  '/settings': RouteChrome.internal,
  '/settings/measurement-sharing': RouteChrome.internal,
  '/settings/notifications': RouteChrome.internal,
  '/settings/privacy': RouteChrome.internal,
  '/settings/privacy/blocked': RouteChrome.internal,
  '/settings/account': RouteChrome.internal,
  '/settings/appearance': RouteChrome.internal,
  '/settings/body': RouteChrome.internal,
  '/settings/parent-approval': RouteChrome.internal,
  '/settings/help': RouteChrome.internal,
  '/settings/roles': RouteChrome.internal,
  '/studio': RouteChrome.internal,
  '/studio/clients': RouteChrome.internal,
  '/studio/clients/:id': RouteChrome.internal,
  '/earnings': RouteChrome.internal,
  '/designer/onboarding': RouteChrome.internal,
  '/designer/onboarding/payout': RouteChrome.internal,
  // Live, events and fashion weeks.
  '/runways': RouteChrome.internal,
  '/live/go': RouteChrome.internal,
  '/live/go/broadcast/:id': RouteChrome.internal,
  '/live/go/summary/:id': RouteChrome.internal,
  '/live/:id': RouteChrome.internal,
  '/events': RouteChrome.internal,
  '/events/new': RouteChrome.internal,
  '/events/mine': RouteChrome.internal,
  '/events/:id': RouteChrome.internal,
  '/events/:id/edit': RouteChrome.internal,
  '/events/:id/tickets': RouteChrome.internal,
  '/events/:id/invites': RouteChrome.internal,
  '/events/:id/attendees': RouteChrome.internal,
  '/events/:id/press-kit': RouteChrome.internal,
  '/events/:id/press': RouteChrome.internal,
  '/tickets': RouteChrome.internal,
  '/event-invites': RouteChrome.internal,
  '/under-review/:id': RouteChrome.internal,
  '/fashion-weeks': RouteChrome.internal,
  '/fashion-weeks/:id': RouteChrome.internal,
  // Ads.
  '/ads': RouteChrome.internal,
  '/ads/new': RouteChrome.internal,
  '/ads/receipts': RouteChrome.internal,
  '/ads/:id': RouteChrome.internal,
  '/ads/:id/review': RouteChrome.internal,
  '/ads/:id/edit': RouteChrome.internal,
  '/ads/:id/pay': RouteChrome.internal,
  '/ads/:id/end': RouteChrome.internal,
  '/ads/:id/add-budget': RouteChrome.internal,
  // Press.
  '/press': RouteChrome.internal,
  '/press/replays': RouteChrome.internal,
  '/press-profile/:username': RouteChrome.internal,
  '/press-kit/designer/:username': RouteChrome.internal,
  '/staff/verifications': RouteChrome.internal,
  // Wholesale.
  '/buyer': RouteChrome.internal,
  '/wholesale/orders': RouteChrome.internal,
  '/wholesale/orders/:id': RouteChrome.internal,
  '/wholesale/samples/:id': RouteChrome.internal,
  '/wholesale/inquiries': RouteChrome.internal,
  '/wholesale/inquiries/:id': RouteChrome.internal,
  '/wholesale/settings': RouteChrome.internal,
  '/wholesale/:username': RouteChrome.internal,
  // Models.
  '/models': RouteChrome.internal,
  '/models/edit': RouteChrome.internal,
  '/models/:username': RouteChrome.internal,
  '/bookings': RouteChrome.internal,
};
