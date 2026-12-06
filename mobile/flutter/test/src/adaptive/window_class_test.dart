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
    test('column widths match the frames', () {
      expect(AdaptiveMetrics.columnWidth(744, 636), 520);
      expect(AdaptiveMetrics.columnWidth(834, 726), 560);
      expect(AdaptiveMetrics.columnWidth(1133, 1025), 560);
      expect(AdaptiveMetrics.columnWidth(1194, 1086), 560);
    });

    test('a narrow window shrinks the column to fit', () {
      expect(AdaptiveMetrics.columnWidth(620, 500), 500);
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

    test('feed pages are a column, panes lay themselves in a region', () {
      expect(
        adaptiveSpecFor('/', WindowClass.medium).kind,
        AdaptiveFrameKind.column,
      );
      expect(
        adaptiveSpecFor('/discover', WindowClass.expanded).kind,
        AdaptiveFrameKind.column,
      );
      expect(
        adaptiveSpecFor('/messages', WindowClass.medium).kind,
        AdaptiveFrameKind.region,
      );
      expect(adaptiveSpecFor('/reels', WindowClass.medium).immersive, isTrue);
    });

    test('notifications, profile and settings split only when expanded', () {
      for (final path in <String>['/notifications', '/profile']) {
        expect(
          adaptiveSpecFor(path, WindowClass.medium).kind,
          AdaptiveFrameKind.column,
          reason: path,
        );
        expect(
          adaptiveSpecFor(path, WindowClass.expanded).kind,
          AdaptiveFrameKind.region,
          reason: path,
        );
      }
      expect(
        adaptiveSpecFor('/settings/account', WindowClass.medium).kind,
        AdaptiveFrameKind.column,
      );
      expect(
        adaptiveSpecFor('/settings/account', WindowClass.expanded).kind,
        AdaptiveFrameKind.region,
      );
    });

    test('post detail widens to its two panes when expanded', () {
      expect(
        adaptiveSpecFor('/post/p', WindowClass.medium).columnWidth,
        isNull,
      );
      expect(
        adaptiveSpecFor('/post/p', WindowClass.expanded).columnWidth,
        AdaptiveMetrics.postWidth,
      );
    });
  });
}
