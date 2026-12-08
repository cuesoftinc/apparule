import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// What names a gated part in a screen, shell or route file: the way into
/// it (its routes, its tab, its list) and the data that draws it.
const Map<String, List<String>> _markers = <String, List<String>>{
  'reels': <String>[
    'ReelsRoute(',
    'ReelRecordRoute(',
    'ReelDetailsRoute(',
    'ReelPostingRoute(',
    'reelRepositoryProvider',
    'AppTab.reels',
    'AdaptiveDestination.reels',
    'ProfileTab.reels',
    'FeedReelItem(',
    'storyModeReel',
  ],
  'live': <String>[
    'LiveViewerRoute(',
    'GoLiveRoute(',
    'GoLiveBroadcastRoute(',
    'StoryTrayKind.live',
    '.liveNow()',
    'NotificationKind.liveStarted',
    'eventWatchLive',
  ],
  'uploadsImages': <String>['ComposerRoute(', 'StoryCreatorRoute('],
  'adsMedia': <String>['AdsCreateRoute(', 'AdEditRoute('],
};

/// What going through the one capabilities provider looks like in a file.
const Map<String, List<String>> _through = <String, List<String>>{
  'reels': <String>[
    'Capability.reels',
    'shellTabsProvider',
    'railDestinationsProvider',
    'profileTabsProvider',
  ],
  'live': <String>['Capability.live'],
  'uploadsImages': <String>['Capability.uploadsImages'],
  'adsMedia': <String>['Capability.adsMedia'],
};

/// Files that name a part without reading the provider themselves, each
/// with the gate that already stands in front of it. Every entry must still
/// name the part, so the list cannot rot.
const Map<String, Map<String, String>>
_behindAGate = <String, Map<String, String>>{
  'lib/src/core/ui/app_shell.dart': <String, String>{
    'reels':
        'colours the bar over Reels; the tabs come from '
        'shellTabsProvider in routes.dart',
  },
  'lib/src/core/ui/side_rail.dart': <String, String>{
    'reels': 'draws the items it is given (railDestinationsProvider)',
  },
  'lib/src/core/ui/adaptive/adaptive_spec.dart': <String, String>{
    'reels':
        'frames a path; the rail items come from '
        'railDestinationsProvider',
  },
  'lib/src/features/feed/presentation/home_screen.dart': <String, String>{
    'reels':
        'its Reel cards come from homeFeedListProvider, which '
        'drops them where Reels are off',
    'live':
        'its LIVE ring comes from homeStoryTrayProvider, which '
        'drops it where live is off',
  },
  'lib/src/features/feed/presentation/post_feed_card.dart': <String, String>{
    'live':
        'reads the ring of a tray that homeStoryTrayProvider '
        'already filtered',
  },
  'lib/src/features/profile/presentation/profile_tiles.dart': <String, String>{
    'reels': 'loads the tab profileTabsProvider offered',
  },
  'lib/src/features/profile/presentation/notification_route.dart':
      <String, String>{
        'live':
            'maps a row of notificationsViewModelProvider, which '
            'drops live starts where live is off',
      },
  'lib/src/features/profile/presentation/notifications_screen.dart':
      <String, String>{
        'live': 'draws the rows of notificationsViewModelProvider',
      },
  'lib/src/features/ads/presentation/ads_create_screen.dart': <String, String>{
    'uploadsImages':
        'behind the adsMedia create gate; ad creatives '
        'and photos run on the same upload check',
  },
  'lib/src/features/reels/presentation/reel_record_screen.dart':
      <String, String>{
        'uploadsImages':
            'behind the reels create gate; the server runs '
            'Reels only with video and photo uploads on',
      },
  'lib/src/features/stories/presentation/own_story_screen.dart':
      <String, String>{
        'uploadsImages':
            'hands over to StoryCreatorRoute, a create gate '
            'that says so where photos are off',
      },
};

/// The screen each gated route draws, and whether it makes something new
/// (a create gate, failing closed).
const Map<String, ({String capability, bool create})> _gatedScreens =
    <String, ({String capability, bool create})>{
      'ReelsScreen(': (capability: 'reels', create: false),
      'ReelRecordScreen(': (capability: 'reels', create: true),
      'ReelDetailsScreen(': (capability: 'reels', create: true),
      'ReelPostingScreen(': (capability: 'reels', create: true),
      'LiveViewerScreen(': (capability: 'live', create: false),
      'GoLiveScreen(': (capability: 'live', create: true),
      'GoLiveBroadcastScreen(': (capability: 'live', create: true),
      'ComposerScreen(': (capability: 'uploadsImages', create: true),
      'StoryCreatorScreen(': (capability: 'uploadsImages', create: true),
      'AdsCreateScreen(': (capability: 'adsMedia', create: true),
    };

bool _screenSide(String path) =>
    !path.endsWith('.g.dart') &&
    !path.endsWith('.freezed.dart') &&
    !path.contains('/data/') &&
    !path.contains('/domain/') &&
    !path.startsWith('lib/src/features/capabilities/') &&
    path != 'lib/src/routing/routes.dart' &&
    path != 'lib/src/app/di.dart';

/// The parts a feature's own screens may name freely: they are reached only
/// through a route gate of that part.
bool _ownFeature(String path, String capability) => switch (capability) {
  'reels' => path.startsWith('lib/src/features/reels/'),
  'live' =>
    path.contains('/live_events/presentation/go_live') ||
        path.contains('/live_events/presentation/live_viewer'),
  _ => false,
};

void main() {
  test('every screen reads a gated part through the capabilities provider', () {
    final findings = <String>[];
    var scanned = 0;
    for (final entity in Directory('lib/src').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      final path = entity.path;
      if (!_screenSide(path)) continue;
      scanned++;
      final source = entity.readAsStringSync();
      for (final MapEntry(key: capability, value: marks) in _markers.entries) {
        final named = marks.where(source.contains).toList();
        if (named.isEmpty || _ownFeature(path, capability)) continue;
        if (_through[capability]!.any(source.contains)) continue;
        if (_behindAGate[path]?.containsKey(capability) ?? false) continue;
        findings.add('$path names $capability (${named.join(', ')})');
      }
    }
    expect(scanned, greaterThan(100), reason: 'run from mobile/flutter');
    expect(findings, isEmpty, reason: findings.join('\n'));
  });

  test('every listed exception still names its part', () {
    for (final MapEntry(key: path, value: parts) in _behindAGate.entries) {
      final source = File(path).readAsStringSync();
      for (final capability in parts.keys) {
        expect(
          _markers[capability]!.any(source.contains),
          isTrue,
          reason: '$path no longer names $capability: drop the entry',
        );
      }
    }
  });

  test('every gated screen is drawn behind its gate', () {
    final routes = File('lib/src/routing/routes.dart').readAsStringSync();
    final findings = <String>[];
    var seen = 0;
    for (final MapEntry(key: screen, value: gate) in _gatedScreens.entries) {
      var from = 0;
      while (true) {
        final at = routes.indexOf(screen, from);
        if (at < 0) break;
        from = at + screen.length;
        seen++;
        final start = routes.lastIndexOf('Widget build(', at);
        final body = routes.substring(start, at);
        final gated =
            body.contains('CapabilityGate(') &&
            body.contains('capability: Capability.${gate.capability},');
        final closed = body.contains('create: true');
        if (!gated) findings.add('$screen is not behind its gate');
        if (gate.create && !closed) {
          findings.add('$screen makes something new but fails open');
        }
        if (!gate.create && closed) {
          findings.add('$screen only reads but fails closed');
        }
      }
    }
    expect(seen, greaterThanOrEqualTo(_gatedScreens.length));
    expect(findings, isEmpty, reason: findings.join('\n'));
  });
}
