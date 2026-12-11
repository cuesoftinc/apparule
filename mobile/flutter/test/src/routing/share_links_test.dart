import 'package:apparule/src/core/share_links.dart';
import 'package:apparule/src/features/reels/data/reel_json.dart';
import 'package:apparule/src/routing/share_link_routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  test('every shared link has a route that opens it', () {
    final paths = shareLinkRoutes.whereType<GoRoute>().map((r) => r.path);
    expect(
      paths,
      containsAll(<String>['/p/:id', '/u/:username', '/e/:id', '/reels/:id']),
    );
    expect(postShareLink('a'), 'https://apparule.cuesoft.io/p/a');
    expect(reelShareLink('a'), 'https://apparule.cuesoft.io/reels/a');
    expect(profileShareLink('ada'), 'https://apparule.cuesoft.io/u/ada');
    expect(eventShareLink('e1'), 'https://apparule.cuesoft.io/e/e1');
    expect(reelLocation('r1'), '/reels/r1');
  });

  test('only a shared link is kept through sign-in', () {
    for (final path in <String>[
      '/p/a',
      '/u/ada',
      '/e/e1',
      '/reels/r1',
      '/stories/ada',
    ]) {
      expect(isShareLinkPath(path), isTrue, reason: path);
    }
    for (final path in <String>[
      '/p/',
      '/post/a',
      '/profile/ada',
      '/home',
      '/signin',
      '/orders/o1',
    ]) {
      expect(isShareLinkPath(path), isFalse, reason: path);
    }
  });

  test('a reel reads its Try On flag', () {
    Map<String, dynamic> json(Object? ready) => <String, dynamic>{
      'id': 'r1',
      'designer': <String, dynamic>{
        'id': 'd',
        'username': 'ada',
        'display_name': 'Ada',
      },
      'created_at': '2026-12-01T00:00:00Z',
      'try_on_ready': ready,
    };
    expect(reelFromJson(json(true)).tryOnReady, isTrue);
    expect(reelFromJson(json(null)).tryOnReady, isFalse);
  });
}
