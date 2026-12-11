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
      r'Alignment\.(center|top|bottom)(Left|Right)|TextAlign\.(left|right)\b|BorderRadius\.only\(',
    );
    var scanned = 0;
    final found = <String>[];
    for (final e in Directory('lib/src').listSync(recursive: true)) {
      if (e is! File || !e.path.endsWith('.dart')) continue;
      final rel = e.path.replaceFirst('lib/src/', '');
      if (rel.endsWith('.g.dart') || media.contains(rel)) continue;
      scanned++;
      final source = e.readAsStringSync();
      var n = 0;
      for (final line in source.split('\n')) {
        n++;
        if (line.trimLeft().startsWith('//')) continue;
        if (physical.hasMatch(line)) {
          found.add('$rel:$n: ${line.trim()}');
        }
      }
      found.addAll(_physicalCalls(rel, source));
    }
    expect(scanned, greaterThan(300));
    expect(found, isEmpty);
  });

  test('the guard sees a multi-line EdgeInsets.only and a one-sided '
      'Positioned', () {
    const bad = '''
child: Padding(
  padding: EdgeInsets.only(
    left: 16,
    right: 16,
    top: 8,
  ),
  child: Stack(children: [
    // it's a comment with an apostrophe and a ( inside
    Positioned(right: 12, top: 12, child: Text('(,)')),
    Positioned(left: 0, right: 0, child: Text('stretched')),
    Positioned.fill(child: SizedBox()),
    PositionedDirectional(end: 12, child: SizedBox()),
    EdgeInsetsDirectional.only(start: 4, end: 4),
    EdgeInsets.only(top: 4, bottom: 2),
  ]),
)
''';
    final found = _physicalCalls('sample.dart', bad);
    expect(found, hasLength(2), reason: '$found');
    expect(found.first, contains('sample.dart:2'));
    expect(found.last, contains('sample.dart:9'));
  });
}

/// The `EdgeInsets.only` calls that name a left or a right, and the `Positioned`
/// calls that name only one of the two: neither mirrors in Arabic. They are
/// found by their parentheses, so a call split over lines is read whole.
List<String> _physicalCalls(String rel, String source) {
  final out = <String>[];
  for (final MapEntry(key: call, value: pattern)
      in <String, RegExp>{
        'EdgeInsets.only': RegExp(r'(?<![\w.])EdgeInsets\.only\('),
        'Positioned': RegExp(r'(?<![\w.])Positioned\('),
      }.entries) {
    for (final match in pattern.allMatches(source)) {
      final line = '\n'.allMatches(source.substring(0, match.start)).length + 1;
      final text = source.split('\n')[line - 1];
      if (text.trimLeft().startsWith('//')) continue;
      final keys = _argumentNames(source, match.end - 1);
      final left = keys.contains('left');
      final right = keys.contains('right');
      final bad = call == 'Positioned' ? left != right : left || right;
      if (bad) out.add('$rel:$line: $call(${keys.join(', ')})');
    }
  }
  out.sort();
  return out;
}

/// The names of the named arguments of the call whose `(` is at [open].
List<String> _argumentNames(String source, int open) {
  final names = <String>[];
  var depth = 0;
  var start = open + 1;
  String? quote;
  for (var i = open; i < source.length; i++) {
    final c = source[i];
    if (quote != null) {
      if (c == r'\') {
        i++;
      } else if (c == quote) {
        quote = null;
      }
      continue;
    }
    if (c == '/' && source.startsWith('//', i)) {
      final eol = source.indexOf('\n', i);
      i = eol < 0 ? source.length : eol;
    } else if (c == "'" || c == '"') {
      quote = c;
    } else if (c == '(' || c == '[' || c == '{') {
      depth++;
    } else if (c == ')' || c == ']' || c == '}') {
      depth--;
      if (depth == 0) {
        _name(source.substring(start, i), names);
        break;
      }
    } else if (c == ',' && depth == 1) {
      _name(source.substring(start, i), names);
      start = i + 1;
    }
  }
  return names;
}

void _name(String argument, List<String> names) {
  final m = RegExp(r'^\s*(\w+):').firstMatch(argument);
  if (m != null) names.add(m.group(1)!);
}
