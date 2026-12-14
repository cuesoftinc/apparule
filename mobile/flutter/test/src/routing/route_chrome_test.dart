import 'dart:async';
import 'dart:io';

import 'package:apparule/src/core/ui/app_shell.dart';
import 'package:apparule/src/core/ui/scrolled_under.dart';
import 'package:apparule/src/core/ui/tab_bar.dart';
import 'package:apparule/src/features/auth/data/auth_repository_fake.dart';
import 'package:apparule/src/features/measurements/presentation/measure_tab_screen.dart';
import 'package:apparule/src/routing/route_chrome.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:apparule/src/routing/share_link_routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart' show Override;

import '../../helpers/boot_app.dart';
import '../adaptive/adaptive_helpers.dart';

/// Every GoRoute's full path pattern, with whether it sits in the tab shell.
Map<String, bool> _walk(
  List<RouteBase> routes, {
  String parent = '',
  bool inShell = false,
}) {
  final out = <String, bool>{};
  for (final route in routes) {
    switch (route) {
      case GoRoute(:final path, :final routes):
        final full = path.startsWith('/')
            ? path
            : parent == '/'
            ? '/$path'
            : '$parent/$path';
        out[full] = inShell;
        out.addAll(_walk(routes, parent: full, inShell: inShell));
      case StatefulShellRoute(:final branches):
        for (final branch in branches) {
          out.addAll(_walk(branch.routes, parent: parent, inShell: true));
        }
      case ShellRouteBase(:final routes):
        out.addAll(_walk(routes, parent: parent, inShell: true));
    }
  }
  return out;
}

final Map<String, bool> _table = _walk(<RouteBase>[
  ...$appRoutes,
  ...shareLinkRoutes,
]);

const Set<String> _tabRoots = <String>{
  '/',
  '/discover',
  '/measure',
  '/reels',
  '/profile',
};

/// A concrete location for a path pattern.
String _concrete(String pattern) => pattern.replaceAllMapped(
  RegExp(r':(\w+)'),
  (m) => switch (m[1]) {
    'username' => 'maisonadaora',
    _ => 'fixture-${m[1]}',
  },
);

/// The Dart sources under lib, minus generated code.
Iterable<File> _sources() => Directory('lib')
    .listSync(recursive: true)
    .whereType<File>()
    .where((f) => f.path.endsWith('.dart') && !f.path.endsWith('.g.dart'));

void main() {
  group('every route is classified', () {
    test('the map and the route table hold the same paths', () {
      expect(_table.length, greaterThan(100));
      final missing = _table.keys.where((p) => !routeChrome.containsKey(p));
      final stale = routeChrome.keys.where((p) => !_table.containsKey(p));
      expect(
        missing,
        isEmpty,
        reason: 'a new route must be classified in route_chrome.dart',
      );
      expect(stale, isEmpty, reason: 'route_chrome.dart names a lost route');
    });

    test('the tab shell holds exactly the five tab roots', () {
      final inShell = {
        for (final e in _table.entries)
          if (e.value) e.key,
      };
      final roots = {
        for (final e in routeChrome.entries)
          if (e.value == RouteChrome.tabRoot) e.key,
      };
      expect(roots, _tabRoots);
      expect(inShell, _tabRoots, reason: 'an internal route is in a branch');
    });

    test('only the shell draws the tab bar', () {
      final drawers = _sources()
          .where(
            (f) =>
                f.readAsStringSync().contains(RegExp(r'\bAppTabBar\(')) &&
                !f.path.endsWith('core/ui/tab_bar.dart'),
          )
          .map((f) => f.path)
          .toList();
      expect(drawers, <String>['lib/src/core/ui/app_shell.dart']);
    });

    test('a page pushed by hand goes on the root navigator', () {
      // A page pushed on a branch navigator stays under the tab bar.
      // Navigator.of(context) with no rootNavigator, pushed from at once
      // or through a variable, and the static Navigator.push.
      final push = RegExp(
        r'Navigator\.of\(\s*context\s*,?\s*\)\s*\.push|Navigator\.push\(',
      );
      final held = RegExp(r'(\w+) = Navigator\.of\(\s*context\s*,?\s*\);');
      final offenders = <String>[];
      for (final file in _sources()) {
        final text = file.readAsStringSync();
        for (final m in push.allMatches(text)) {
          final line = text.substring(0, m.start).split('\n').length;
          offenders.add('${file.path}:$line');
        }
        for (final m in held.allMatches(text)) {
          if (text.contains('${m[1]}.push')) offenders.add(file.path);
        }
      }
      expect(offenders, isEmpty);
    });
  });

  testWidgets(
    'the tab bar shows on the tab roots only, and every header takes a '
    'surface once its page scrolls under it',
    (
      tester,
    ) async {
      useWindow(tester, const Size(393, 852));
      await pumpBootedApp(
        tester,
        reducedMotion: true,
        authRepository: AuthRepositoryFake(
          initialSession: AuthRepositoryFake.seedSession,
        ),
        preferences: <String, Object>{'capture_guide_seen': true},
        overrides: <Override>[
          measureBodySurfaceProvider.overrideWithValue(
            (context, spec) => const SizedBox.expand(),
          ),
        ],
      );
      final router = routerOf(tester);
      // The top page's location, pushed pages included.
      String at() => router.routerDelegate.state.uri.path;

      final barred = <String>[];
      final bare = <String>[];
      final unreached = <String>[];
      for (final entry in routeChrome.entries) {
        if (entry.value == RouteChrome.redirect) continue;
        final location = _concrete(entry.key);
        router.go('/');
        await tester.pump(const Duration(milliseconds: 400));
        if (entry.value == RouteChrome.tabRoot) {
          router.go(location);
        } else {
          // Opened from a tab, as the app opens it: the shell stays below.
          unawaited(router.push<void>(location));
        }
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 200));
        }
        // A page that fails on a fixture id still draws its frame.
        tester.takeException();
        if (at() != location) {
          unreached.add('${entry.key} -> ${at()}');
          continue;
        }
        if (entry.value == RouteChrome.sheet) {
          // Under a sheet the bar may show dimmed, but takes no tap.
          if (find.byType(AppTabBar).hitTestable().evaluate().isNotEmpty) {
            barred.add(entry.key);
          }
          continue;
        }
        final shown = find.byType(AppTabBar).evaluate().isNotEmpty;
        if (shown != (entry.value == RouteChrome.tabRoot)) {
          barred.add(entry.key);
        }
        if (entry.value == RouteChrome.internal) {
          await _scrollUnderHeader(tester, entry.key, bare);
        }
      }
      expect(barred, isEmpty, reason: 'pages drawn with the wrong tab bar');
      expect(bare, isEmpty, reason: 'headers with no surface over content');
      // Only sign-in and the parent's hold turn a signed-in account away,
      // and the Reel steps go back to the recorder without a recording.
      expect(unreached, <String>[
        '/signin -> /',
        '/signin/code -> /',
        '/parent-approval -> /',
        '/create/reel/details -> /create/reel',
        '/create/reel/posting -> /create/reel',
      ]);
      // Back on a tab, the shell and its bar are there again.
      router.go('/');
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(AppShell), findsOneWidget);
      expect(find.byType(AppTabBar), findsOneWidget);
    },
  );
}

/// Scrolls the page's main vertical scroller, if it can scroll, and records
/// [route] in [bare] when a header on the page then has no surface.
Future<void> _scrollUnderHeader(
  WidgetTester tester,
  String route,
  List<String> bare,
) async {
  ScrollableState? main;
  var area = 0.0;
  for (final element in find.byType(Scrollable).evaluate()) {
    final state = (element as StatefulElement).state as ScrollableState;
    final box = element.renderObject as RenderBox?;
    if (box == null || !box.hasSize || !state.position.hasContentDimensions) {
      continue;
    }
    if (state.position.axis != Axis.vertical ||
        state.position.maxScrollExtent < 80) {
      continue;
    }
    final size = box.size.width * box.size.height;
    if (size > area) {
      area = size;
      main = state;
    }
  }
  if (main == null) return;
  main.position.jumpTo(60);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  final headers = find
      .byType(ScrolledUnderSurface)
      .evaluate()
      .map((e) => (e as StatefulElement).state as ScrolledUnderSurfaceState)
      .where((s) => s.widget.enabled);
  if (headers.isNotEmpty && headers.every((s) => !s.scrolledUnder)) {
    bare.add(route);
  }
}
