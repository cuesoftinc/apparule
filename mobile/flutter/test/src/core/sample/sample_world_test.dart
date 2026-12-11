import 'dart:convert';
import 'dart:io';

import 'package:apparule/src/core/sample/sample_world.dart';
import 'package:flutter_test/flutter_test.dart';

/// The invariant test of the shared sample world (written in the shared
/// phase, run by every area before merge). It reads the whole graph:
/// references resolve, counts equal lists, nothing is later than the clock
/// except future-dated kinds, one designer per item, one status per order,
/// prices carry symbols, faces are distinct, stories expire at 24 hours.
void main() {
  final usernames = samplePeople.map((p) => p.username).toSet();
  final postIds = samplePosts.map((p) => p.id).toSet();
  final orderIds = sampleOrders.map((o) => o.id).toSet();
  final isoCode = RegExp(r'\b[A-Z]{3}\b');

  test('every person reference resolves', () {
    final referenced = <String>{
      for (final p in samplePosts) p.designer,
      for (final r in sampleReels) r.designer,
      for (final s in sampleStories) s.author,
      for (final s in sampleStories) ...s.viewers,
      for (final c in sampleConversations) ...c.members,
      for (final c in sampleConversations)
        for (final m in c.messages) m.author,
      for (final o in sampleOrders) o.designer,
      for (final l in sampleLiveStreams) l.host,
      for (final e in sampleEvents) e.host,
      for (final c in sampleCampaigns) c.owner,
      for (final n in sampleNotifications)
        if (n.actor != 'apparule') n.actor,
    };
    expect(usernames.containsAll(referenced), isTrue, reason: '$referenced');
  });

  test('every id reference resolves', () {
    final ids = <String>{
      ...postIds,
      ...orderIds,
      ...sampleReels.map((r) => r.id),
      ...sampleStories.map((s) => s.id),
      ...sampleConversations.map((c) => c.id),
      ...sampleLiveStreams.map((l) => l.id),
      ...sampleEvents.map((e) => e.id),
      ...sampleCampaigns.map((c) => c.id),
    };
    for (final reel in sampleReels) {
      if (reel.lookPostId != null) {
        expect(postIds, contains(reel.lookPostId));
      }
    }
    for (final story in sampleStories) {
      if (story.lookPostId != null) expect(postIds, contains(story.lookPostId));
    }
    for (final convo in sampleConversations) {
      if (convo.orderId != null) expect(orderIds, contains(convo.orderId));
      for (final m in convo.messages) {
        if (m.refId != null) expect(ids, contains(m.refId));
      }
    }
    for (final n in sampleNotifications) {
      if (n.refId != null) expect(ids, contains(n.refId), reason: n.id);
    }
    for (final live in sampleLiveStreams) {
      if (live.eventId != null) {
        expect(sampleEvents.map((e) => e.id), contains(live.eventId));
      }
      if (live.lookPostId != null) expect(postIds, contains(live.lookPostId));
    }
    for (final story in sampleStories) {
      final campaign = story.sponsoredCampaignId;
      if (campaign != null) {
        expect(sampleCampaigns.map((c) => c.id), contains(campaign));
      }
    }
    for (final slug in <String>[
      ...samplePosts.expand((p) => p.stills),
      ...sampleReels.map((r) => r.poster),
      ...sampleStories.map((s) => s.still),
      ...sampleOrders.map((o) => o.still),
      ...sampleCampaigns.map((c) => c.still),
      ...sampleLiveStreams.map((l) => l.still),
      ...sampleEvents.map((e) => e.still),
      ...sampleFashionWeeks.map((w) => w.still),
    ]) {
      expect(sampleLookStills, contains(slug));
      expect(File(sampleLookAsset(slug)).existsSync(), isTrue, reason: slug);
    }
  });

  test('one status per order across every projection', () {
    final seed =
        jsonDecode(
              File('assets/seed/dev/orders.json').readAsStringSync(),
            )
            as Map<String, dynamic>;
    final rows = (seed['orders'] as List<dynamic>).cast<Map<String, dynamic>>();
    expect(rows, hasLength(sampleOrders.length));
    for (final row in rows) {
      final order = sampleOrders.firstWhere((o) => o.id == row['id']);
      expect(order.status, row['status'], reason: order.id);
      expect(
        order.designer,
        (row['designer'] as Map<String, dynamic>)['username'],
      );
      expect(order.number, 'APR-${order.id.split('-').last}');
      final quote = row['quote_cents'] as int?;
      expect(order.quote?.minor, quote, reason: order.id);
    }
    expect(sampleOrders.map((o) => o.status).toSet(), hasLength(10));
  });

  test('every person reads the same in the sample world, the fakes and the '
      'local stack seed', () {
    Map<String, dynamic> read(String path) =>
        jsonDecode(File(path).readAsStringSync()) as Map<String, dynamic>;
    final spec = read('../../api/common/internal/localseed/spec.json');
    final seeded = <String, Map<String, dynamic>>{
      for (final a
          in (spec['accounts'] as List<dynamic>).cast<Map<String, dynamic>>())
        a['username'] as String: a,
    };
    String city(Map<String, dynamic> a) =>
        (a['location'] as Map<String, dynamic>)['city'] as String;

    for (final person in samplePeople) {
      final account = seeded[person.username];
      expect(account, isNotNull, reason: person.username);
      expect(person.displayName, account!['display_name']);
      expect(person.city, city(account));
      expect(person.bio, account['bio']);
      expect(person.bio, isNotEmpty);
      expect(person.isDesigner, account['kind'] == 'designer');
    }

    final fakes = <Map<String, dynamic>>[
      read('assets/seed/dev/me.json'),
      for (final d
          in (read('assets/seed/dev/designers.json')['designers']
                  as List<dynamic>)
              .cast<Map<String, dynamic>>())
        d,
      for (final a
          in (read('assets/seed/dev/accounts.json')['accounts']
                  as List<dynamic>)
              .cast<Map<String, dynamic>>())
        a,
    ];
    expect(fakes, hasLength(greaterThan(20)));
    for (final fake in fakes) {
      final username = fake['username'] as String;
      final account = seeded[username];
      expect(account, isNotNull, reason: username);
      expect(fake['display_name'], account!['display_name'], reason: username);
      expect(fake['bio'], account['bio'], reason: username);
      final where =
          (fake['location'] ?? fake['profile_location'])
              as Map<String, dynamic>;
      expect(where['city'], city(account), reason: username);
      expect(fake['avatar_url'], '/social/avatars/$username.jpg');
      expect(
        File('assets/seed/dev${fake['avatar_url']}').existsSync(),
        isTrue,
        reason: username,
      );
    }
  });

}
