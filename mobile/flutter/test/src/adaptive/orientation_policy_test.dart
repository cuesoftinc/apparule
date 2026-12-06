import 'dart:ui' show Size;

import 'package:apparule/src/core/ui/adaptive/orientation_policy.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('OrientationPolicy', () {
    test('phone sizes lock portrait', () {
      for (final size in const <Size>[
        Size(360, 800),
        Size(393, 852),
        Size(412, 915),
        Size(430, 932),
        Size(599, 900),
        Size(852, 393),
        Size(915, 412),
        Size(599, 1200),
      ]) {
        expect(OrientationPolicy.locksPortrait(size), isTrue, reason: '$size');
        expect(OrientationPolicy.allowed(size), <DeviceOrientation>[
          DeviceOrientation.portraitUp,
        ]);
      }
    });

    test('600 dp and wider are free', () {
      for (final size in const <Size>[
        Size(600, 960),
        Size(744, 1133),
        Size(834, 1194),
        Size(1280, 800),
        Size(1133, 744),
        Size(673, 841),
        Size(900, 1200),
      ]) {
        expect(OrientationPolicy.locksPortrait(size), isFalse, reason: '$size');
        expect(OrientationPolicy.allowed(size), isEmpty);
      }
    });

    test('the edge is 600 on the shortest side, either way round', () {
      expect(OrientationPolicy.locksPortrait(const Size(599.9, 2000)), isTrue);
      expect(OrientationPolicy.locksPortrait(const Size(2000, 599.9)), isTrue);
      expect(OrientationPolicy.locksPortrait(const Size(600, 2000)), isFalse);
      expect(OrientationPolicy.locksPortrait(const Size(2000, 600)), isFalse);
    });
  });

  group('OrientationPolicyHost', () {
    final calls = <List<String>>[];

    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, (call) async {
            if (call.method == 'SystemChrome.setPreferredOrientations') {
              calls.add(List<String>.from(call.arguments as List<dynamic>));
            }
            return null;
          });
    });

    tearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    void useDisplay(WidgetTester tester, Size dp, {double ratio = 2}) {
      tester.view.display.devicePixelRatio = ratio;
      tester.view.display.size = dp * ratio;
      tester.view.devicePixelRatio = ratio;
      tester.view.physicalSize = dp * ratio;
      addTearDown(() {
        tester.view.display.reset();
        tester.view.reset();
      });
    }

    Future<void> pumpHost(WidgetTester tester) => tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: OrientationPolicyHost(child: SizedBox.expand()),
      ),
    );

    testWidgets('a phone is locked to portrait once at the root', (
      tester,
    ) async {
      useDisplay(tester, const Size(393, 852));
      await pumpHost(tester);
      expect(calls, <List<String>>[
        <String>['DeviceOrientation.portraitUp'],
      ]);
      await tester.pump();
      expect(calls, hasLength(1));
    });

    testWidgets('a tablet is left free', (tester) async {
      useDisplay(tester, const Size(1280, 800));
      await pumpHost(tester);
      expect(calls, <List<String>>[<String>[]]);
    });

    testWidgets('a fold opening and closing flips the lock', (tester) async {
      useDisplay(tester, const Size(360, 800));
      await pumpHost(tester);
      expect(calls.last, <String>['DeviceOrientation.portraitUp']);

      useDisplay(tester, const Size(673, 841));
      await tester.pump();
      expect(calls.last, isEmpty);

      useDisplay(tester, const Size(360, 800));
      await tester.pump();
      expect(calls.last, <String>['DeviceOrientation.portraitUp']);
      expect(calls, hasLength(3));
    });

    testWidgets('a phone window turned sideways is still locked', (
      tester,
    ) async {
      useDisplay(tester, const Size(852, 393));
      await pumpHost(tester);
      expect(calls.single, <String>['DeviceOrientation.portraitUp']);
    });

    testWidgets('a tablet window shrunk by multi-window stays free', (
      tester,
    ) async {
      tester.view.display.devicePixelRatio = 1;
      tester.view.display.size = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(500, 800);
      addTearDown(() {
        tester.view.display.reset();
        tester.view.reset();
      });
      await pumpHost(tester);
      expect(calls.single, isEmpty);
    });
  });
}
