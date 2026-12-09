import 'package:apparule/src/core/ui/adaptive/adaptive_spec.dart';
import 'package:apparule/src/core/ui/adaptive/window_class.dart';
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

    test('a phone turned sideways stays compact', () {
      expect(WindowClass.of(const Size(852, 393)), WindowClass.compact);
      expect(WindowClass.of(const Size(932, 430)), WindowClass.compact);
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

    test('column widths match the frames', () {
      const clear = AdaptiveMetrics.railClearIos;
      expect(AdaptiveMetrics.columnWidth(744, clear), 468);
      expect(AdaptiveMetrics.columnWidth(834, clear), 528);
      expect(AdaptiveMetrics.columnWidth(1133, clear), 561);
      expect(AdaptiveMetrics.columnWidth(1194, clear), 561);
    });

    test('a column is centred on the window and never under the rail', () {
      const clear = AdaptiveMetrics.railClearIos;
      for (var width = 600.0; width <= 1400; width += 7) {
        final column = AdaptiveMetrics.columnWidth(width, clear);
        final left = (width - column) / 2;
        expect(left, greaterThanOrEqualTo(clear + AdaptiveMetrics.railGap));
      }
      expect(AdaptiveMetrics.columnWidth(600, clear), 372);
    });

    test('discover and post columns fit beside the rail', () {
      const clear = AdaptiveMetrics.railClearIos;
      expect(
        AdaptiveMetrics.discoverWidth(744, WindowClass.medium, clear),
        468,
      );
      expect(
        AdaptiveMetrics.discoverWidth(1133, WindowClass.expanded, clear),
        911,
      );
      expect(
        AdaptiveMetrics.discoverWidth(1194, WindowClass.expanded, clear),
        960,
      );
      expect(AdaptiveMetrics.postWidth(1133, clear), 999);
      expect(AdaptiveMetrics.postWidth(1194, clear), 999);
      expect(AdaptiveMetrics.postWidth(1000, clear), 873);
      expect(AdaptiveMetrics.postLeft(1133, 999), 111);
      expect(AdaptiveMetrics.postLeft(1600, 999), 300.5);
    });

    test('discover columns: 3 under 840, 4 from 840', () {
      expect(AdaptiveMetrics.gridColumns(WindowClass.medium), 3);
      expect(AdaptiveMetrics.gridColumns(WindowClass.expanded), 4);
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

    test('feed, messages and order pages lay themselves in a region', () {
      // Home, Discover, a post and Under Review fill the region (C84).
      for (final path in <String>[
        '/',
        '/discover',
        '/post/p1',
        '/under-review/p1',
      ]) {
        for (final windowClass in <WindowClass>[
          WindowClass.medium,
          WindowClass.expanded,
        ]) {
          expect(
            adaptiveSpecFor(path, windowClass).kind,
            AdaptiveFrameKind.region,
            reason: '$path $windowClass',
          );
        }
      }
      // Messages, notifications, orders and Request an Outfit lay
      // themselves out across the region at every iPad width (C84).
      for (final path in <String>[
        '/messages',
        '/messages/new',
        '/messages/conv-obi',
        '/messages/order/o1',
        '/notifications',
        '/orders',
        '/orders/o1',
        '/request/p1',
      ]) {
        for (final windowClass in <WindowClass>[
          WindowClass.medium,
          WindowClass.expanded,
        ]) {
          expect(
            adaptiveSpecFor(path, windowClass).kind,
            AdaptiveFrameKind.region,
            reason: '$path $windowClass',
          );
        }
      }
      expect(adaptiveSpecFor('/request/p1', WindowClass.medium).rail, isFalse);
      expect(
        adaptiveSpecFor('/stories/a', WindowClass.medium).immersive,
        isTrue,
      );
      expect(adaptiveSpecFor('/capture', WindowClass.medium).grey, isTrue);
      expect(adaptiveSpecFor('/', WindowClass.medium).grey, isFalse);
      expect(adaptiveSpecFor('/reels', WindowClass.medium).immersive, isTrue);
    });

    test('the feed and discovery pages are regions from medium up (C84)', () {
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
          expect(spec.kind, AdaptiveFrameKind.region, reason: path);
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
      'the You pages fill the region beside the rail at every iPad width',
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
            expect(spec.kind, AdaptiveFrameKind.region, reason: path);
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
