import 'dart:io';

import 'package:apparule/src/features/ads/presentation/ads_manager_screen.dart';
import 'package:apparule/src/features/feed/presentation/explore_screen.dart';
import 'package:apparule/src/features/feed/presentation/home_screen.dart';
import 'package:apparule/src/features/live_events/presentation/events_screen.dart';
import 'package:apparule/src/features/live_events/presentation/runways_screen.dart';
import 'package:apparule/src/features/measurements/presentation/vault_screen.dart';
import 'package:apparule/src/features/messaging/presentation/messages_screen.dart';
import 'package:apparule/src/features/orders/presentation/orders_screen.dart';
import 'package:apparule/src/features/press/presentation/press_screen.dart';
import 'package:apparule/src/features/profile/presentation/notifications_screen.dart';
import 'package:apparule/src/features/profile/presentation/profile_screen.dart';
import 'package:apparule/src/features/profile/presentation/roles_screen.dart';
import 'package:apparule/src/features/profile/presentation/settings_screen.dart';
import 'package:apparule/src/features/wholesale/presentation/buyer_screen.dart';
import 'package:apparule/src/features/wholesale/presentation/inquiries_screen.dart';
import 'package:apparule/src/features/wholesale/presentation/wholesale_settings_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../../../helpers/pump_app.dart';

/// Every screen family in Arabic, on a phone and an iPad: right to left, no
/// overflow, and nothing in the sources pinned to the left or the right.
void main() {
  final screens = <String, Widget Function()>{
    'home': () => const HomeScreen(),
    'explore': () => const ExploreScreen(),
    'orders': () => const OrdersScreen(),
    'messages': () => const MessagesScreen(),
    'profile': () => const ProfileScreen(),
    'settings': () => const SettingsScreen(),
    'roles': () => const RolesScreen(),
    'notifications': () => const NotificationsScreen(),
    'vault': () => const VaultScreen(),
    'events': () => const EventsScreen(),
    'runways': () => const RunwaysScreen(),
    'ads': () => const AdsManagerScreen(),
    'press': () => const PressScreen(),
    'buyer': () => const BuyerScreen(),
    'inquiries': () => const InquiriesScreen(),
    'wholesale settings': () => const WholesaleSettingsScreen(),
  };
  const sizes = <String, Size>{
    '393': Size(393, 852),
    '1024': Size(1024, 768),
  };

  for (final MapEntry(key: name, value: build) in screens.entries) {
    for (final MapEntry(key: sizeName, value: size) in sizes.entries) {
      testWidgets('$name reads right to left at $sizeName', (tester) async {
        tester.view
          ..physicalSize = size
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpApp(
          build(),
          locale: const Locale('ar'),
          reducedMotion: true,
        );
        await tester.pump(const Duration(milliseconds: 600));
        expect(tester.takeException(), isNull, reason: '$name overflowed');
        final context = tester.element(find.byType(Material).first);
        expect(Directionality.of(context), TextDirection.rtl);
      });
    }
  }

  test('no source pins a position to the left or the right', () {
    // Media scrubbers and the player's own controls stay left to right.
    const media = <String>{
      'core/ui/trim_bar.dart',
      'core/ui/reel_player.dart',
      'features/stories/presentation/story_player.dart',
    };
    final physical = RegExp(
      r'EdgeInsets\.only\([^)]*\b(left|right):|Alignment\.(center|top|bottom)(Left|Right)|TextAlign\.(left|right)\b|BorderRadius\.only\(',
    );
    var scanned = 0;
    final found = <String>[];
    for (final e in Directory('lib/src').listSync(recursive: true)) {
      if (e is! File || !e.path.endsWith('.dart')) continue;
      final rel = e.path.replaceFirst('lib/src/', '');
      if (rel.endsWith('.g.dart') || media.contains(rel)) continue;
      scanned++;
      var n = 0;
      for (final line in e.readAsLinesSync()) {
        if (line.trimLeft().startsWith('//')) continue;
        if (physical.hasMatch(line) && !_symmetric(line)) {
          found.add('$rel:${n + 1}: ${line.trim()}');
        }
        n++;
      }
    }
    expect(scanned, greaterThan(300));
    expect(found, isEmpty);
  });
}

/// `EdgeInsets.only(left: 12, right: 12, ...)` reads the same both ways.
bool _symmetric(String line) {
  final left = RegExp(r'left: ([^,)]+)').firstMatch(line)?.group(1);
  final right = RegExp(r'right: ([^,)]+)').firstMatch(line)?.group(1);
  return left != null && left == right && !line.contains('Alignment.');
}
