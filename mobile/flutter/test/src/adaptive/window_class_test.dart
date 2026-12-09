import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
import 'package:apparule/src/core/ui/reel_grid_tile.dart';
import 'package:flutter/painting.dart' show Size;
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('WindowClass', () {
    test('bands follow the window width', () {
      expect(WindowClass.of(const Size(375, 812)), WindowClass.compact);
      expect(WindowClass.of(const Size(599, 900)), WindowClass.compact);
      expect(WindowClass.of(const Size(600, 900)), WindowClass.medium);
      expect(WindowClass.of(const Size(744, 1133)), WindowClass.medium);
      expect(WindowClass.of(const Size(834, 1194)), WindowClass.medium);
      expect(WindowClass.of(const Size(839, 1194)), WindowClass.medium);
      expect(WindowClass.of(const Size(840, 700)), WindowClass.expanded);
      expect(WindowClass.of(const Size(1133, 744)), WindowClass.expanded);
      expect(WindowClass.of(const Size(1194, 834)), WindowClass.expanded);
    });

    test('a short wide window keeps the rail but never two panes', () {
      expect(WindowClass.of(const Size(1280, 400)), WindowClass.medium);
      expect(WindowClass.of(const Size(900, 450)), WindowClass.medium);
      expect(WindowClass.of(const Size(700, 400)), WindowClass.medium);
      expect(WindowClass.of(const Size(500, 400)), WindowClass.compact);
      expect(WindowClass.of(const Size(1280, 480)), WindowClass.expanded);
    });

    test('only compact has no rail', () {
      expect(WindowClass.compact.hasRail, isFalse);
      expect(WindowClass.medium.hasRail, isTrue);
      expect(WindowClass.expanded.hasRail, isTrue);
    });
  });

  group('AdaptiveMetrics', () {
    test('the rail pill measures match the frames', () {
      expect(AdaptiveMetrics.railWidth, 72);
      expect(AdaptiveMetrics.railHeight, 408);
      expect(AdaptiveMetrics.railInset, 23);
      expect(AdaptiveMetrics.railClearIos, 95);
      expect(AdaptiveMetrics.splitStart, 111);
      expect(
        AdaptiveMetrics.railPadding * 2 +
            AdaptiveMetrics.railItem +
            AdaptiveMetrics.railPitch * 6,
        AdaptiveMetrics.railHeight,
      );
    });

    test('picture grid columns follow the width at one tile of about 150', () {
      expect(photoGridColumns(393), 3);
      expect(photoGridColumns(585), 3);
      expect(photoGridColumns(762), 5);
      expect(photoGridColumns(1000), 6);
      expect(photoGridColumns(1200), 7);
    });
  });

  group('adaptiveSpecFor', () {
    test('compact windows get the phone frame for every path', () {
      for (final path in <String>['/', '/reels', '/messages', '/settings']) {
        final spec = adaptiveSpecFor(path, WindowClass.compact);
        expect(spec.rail, isFalse, reason: path);
      }
    });

    test('rail tabs and their active item', () {
      final cases = <String, AdaptiveDestination>{
        '/': AdaptiveDestination.home,
        '/post/abc': AdaptiveDestination.home,
        '/reels': AdaptiveDestination.reels,
        '/messages': AdaptiveDestination.messages,
        '/messages/c1': AdaptiveDestination.messages,
        '/discover': AdaptiveDestination.discover,
        '/notifications': AdaptiveDestination.notifications,
        '/profile': AdaptiveDestination.you,
        '/settings/account': AdaptiveDestination.you,
        '/vault': AdaptiveDestination.you,
      };
      for (final entry in cases.entries) {
        final spec = adaptiveSpecFor(entry.key, WindowClass.medium);
        expect(spec.rail, isTrue, reason: entry.key);
        expect(spec.active, entry.value, reason: entry.key);
      }
    });

    test('capture, create, stories and sign-in hide the rail', () {
      for (final path in <String>[
        '/capture',
        '/capture/guide',
        '/create/story',
        '/stories/own',
        '/signin',
        '/welcome',
        '/live/go',
      ]) {
        expect(adaptiveSpecFor(path, WindowClass.medium).rail, isFalse);
      }
    });

    test('feed, messages and order pages: rail, ground and immersive', () {
      expect(adaptiveSpecFor('/request/p1', WindowClass.medium).rail, isFalse);
      expect(
        adaptiveSpecFor('/stories/a', WindowClass.medium).immersive,
        isTrue,
      );
      expect(adaptiveSpecFor('/capture', WindowClass.medium).grey, isTrue);
      expect(adaptiveSpecFor('/', WindowClass.medium).grey, isFalse);
      expect(adaptiveSpecFor('/reels', WindowClass.medium).immersive, isTrue);
    });

    test('the feed and discovery pages keep the rail from medium up (C84)', () {
      for (final path in <String>[
        '/',
        '/discover',
        '/explore',
        '/post/p',
        '/post/p/comments',
        '/under-review/r',
      ]) {
        for (final windowClass in <WindowClass>[
          WindowClass.medium,
          WindowClass.expanded,
        ]) {
          final spec = adaptiveSpecFor(path, windowClass);
          expect(spec.rail, isTrue, reason: path);
        }
        expect(
          adaptiveSpecFor(path, WindowClass.compact),
          same(AdaptiveSpec.phone),
          reason: path,
        );
      }
    });

    test(
      'the You pages are pages of the You tab at every iPad width',
      () {
        for (final path in <String>[
          '/profile',
          '/profile/edit',
          '/profile/iyabo.asooke',
          '/profile/iyabo.asooke/followers',
          '/settings',
          '/settings/account',
          '/vault',
          '/earnings',
          '/designer/onboarding',
          '/designer/onboarding/payout',
          '/ads',
          '/ads/new',
          '/ads/receipts',
          '/ads/cmp-1',
          '/ads/cmp-1/pay',
        ]) {
          for (final windowClass in <WindowClass>[
            WindowClass.medium,
            WindowClass.expanded,
          ]) {
            final spec = adaptiveSpecFor(path, windowClass);
            expect(spec.active, AdaptiveDestination.you, reason: path);
          }
          expect(
            adaptiveSpecFor(path, WindowClass.compact),
            AdaptiveSpec.phone,
          );
        }
      },
    );
  });
}
