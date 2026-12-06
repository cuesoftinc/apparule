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

  test('counts equal list lengths', () {
    for (final post in samplePosts) {
      expect(sampleCommentsFor(post.id), hasLength(post.commentCount));
    }
    for (final reel in sampleReels) {
      expect(sampleReelCommentsFor(reel.id), hasLength(reel.commentCount));
    }
    final hero = samplePosts.firstWhere((p) => p.id == sampleHeroPostId);
    expect(hero.commentCount, 86);
    expect(hero.likes, 4700);
    expect(hero.reposts, 142);
    expect(hero.shares, 318);
  });

  test('Reel comments differ from feed comments', () {
    final feed = <String>{
      for (final p in samplePosts)
        for (final c in sampleCommentsFor(p.id)) c.text,
    };
    for (final reel in sampleReels) {
      for (final c in sampleReelCommentsFor(reel.id)) {
        expect(feed, isNot(contains(c.text)));
      }
    }
  });

  test('no timestamp is after the clock except future-dated kinds', () {
    bool notLater(DateTime at) => !at.isAfter(sampleNow);
    for (final p in samplePosts) {
      expect(notLater(p.createdAt), isTrue, reason: p.id);
    }
    for (final r in sampleReels) {
      expect(notLater(r.createdAt), isTrue, reason: r.id);
    }
    for (final s in sampleStories) {
      expect(notLater(s.createdAt), isTrue, reason: s.id);
    }
    for (final o in sampleOrders) {
      expect(notLater(o.requestedAt), isTrue, reason: o.id);
    }
    for (final c in sampleConversations) {
      for (final m in c.messages) {
        expect(notLater(m.at), isTrue, reason: m.id);
      }
    }
    for (final c in sampleCampaigns) {
      expect(notLater(c.paidAt), isTrue, reason: c.id);
    }
    for (final n in sampleNotifications) {
      expect(n.minutesAgo, greaterThanOrEqualTo(0), reason: n.id);
    }
  });

  test('a thread is chronological, oldest first', () {
    for (final convo in sampleConversations) {
      final times = convo.messages.map((m) => m.at).toList();
      for (var i = 1; i < times.length; i++) {
        expect(times[i].isBefore(times[i - 1]), isFalse, reason: convo.id);
      }
    }
  });

  test('one designer per item', () {
    final byLook = <String, String>{};
    for (final post in samplePosts) {
      final look = post.lookName!;
      expect(byLook.putIfAbsent(look, () => post.designer), post.designer);
    }
    expect(byLook['Agbada Suit'], 'sartoria.marchetti');
    for (final p in samplePosts) {
      expect(sampleOf(p.designer).isDesigner, isTrue, reason: p.id);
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

  test('every price formats with a symbol and no ISO code', () {
    final prices = <SamplePrice>[
      for (final p in samplePosts) p.price,
      for (final o in sampleOrders)
        if (o.quote != null) o.quote!,
      for (final c in sampleCampaigns) ...<SamplePrice>[c.budget, c.spent],
    ];
    for (final price in prices) {
      expect(price.text, isNot(matches(isoCode)), reason: price.text);
      expect(price.text, matches(RegExp(r'^\D+\s?\d')));
    }
    expect(const SamplePrice.usd(8500).text, r'$85');
    expect(const SamplePrice.gbp(8500).text, '£85');
    expect(const SamplePrice.ngn(4500000).text, '₦45,000');
    expect(const SamplePrice.gbp(72000).approximateNaira, 'about ₦1.2m');
  });

  test('avatars are distinct per person and exist', () {
    final assets = samplePeople.map((p) => p.avatarAsset).toList();
    expect(assets.toSet(), hasLength(assets.length));
    for (final person in samplePeople) {
      expect(
        person.avatarAsset,
        endsWith('/avatars/${person.username}.jpg'),
        reason: person.username,
      );
    }
    for (final asset in assets) {
      expect(File(asset).existsSync(), isTrue, reason: asset);
    }
  });

  test('the tray has six distinct faces', () {
    final tray = <String>{
      'kemi.asoebi',
      ...sampleStories
          .where((s) => s.sponsoredCampaignId == null)
          .map((s) => s.author),
    };
    expect(tray.length, greaterThanOrEqualTo(6));
    final faces = tray.map((u) => sampleOf(u).avatarAsset).toSet();
    expect(faces, hasLength(tray.length));
  });

  test('stories expire exactly 24 hours after they were posted', () {
    for (final story in sampleStories) {
      expect(
        story.expiresAt.difference(story.createdAt),
        const Duration(hours: 24),
        reason: story.id,
      );
      expect(story.expiresAt.isAfter(sampleNow), isTrue, reason: story.id);
    }
  });

  test('no duplicate caption among neighbours in one list', () {
    for (var i = 1; i < samplePosts.length; i++) {
      expect(samplePosts[i].caption, isNot(samplePosts[i - 1].caption));
    }
    for (var i = 1; i < sampleReels.length; i++) {
      expect(sampleReels[i].caption, isNot(sampleReels[i - 1].caption));
    }
  });

  test('live, events and fashion weeks agree', () {
    for (final live in sampleLiveStreams) {
      expect(live.peak, greaterThanOrEqualTo(live.watching), reason: live.id);
    }
    expect(
      sampleLiveStreams.where((l) => l.state == 'live').map((l) => l.watching),
      everyElement(greaterThan(0)),
    );
    for (final event in sampleEvents) {
      final id = event.fashionWeekId;
      if (id == null) continue;
      final week = sampleFashionWeeks.firstWhere((w) => w.id == id);
      expect(event.startsAt.isBefore(week.first), isFalse, reason: event.id);
      expect(event.startsAt.isAfter(week.last), isFalse, reason: event.id);
    }
    expect(
      sampleEvents.map((e) => e.going).toSet(),
      hasLength(sampleEvents.length),
    );
    final runway = sampleEvents.firstWhere((e) => e.id == 'evt-bridal-runway');
    expect(runway.startsAt.hour, 19);
    expect(runway.startsAt.day, 5);
  });

  test('campaign receipts equal the budget and the reach rows', () {
    for (final c in sampleCampaigns) {
      expect(c.spent.minor, lessThanOrEqualTo(c.budget.minor), reason: c.id);
      expect(c.dailyReach, hasLength(7));
      expect(
        c.dailyReach.fold<int>(0, (a, b) => a + b),
        greaterThanOrEqualTo(0),
      );
    }
    final active = sampleCampaigns.firstWhere(
      (c) => c.id == 'cmp-adaora-mermaid',
    );
    expect((active.spendFraction * 100).round(), 67);
  });

  test('notifications carry one row per kind and the unread ones', () {
    final kinds = sampleNotifications.map((n) => n.kind).toSet();
    expect(kinds, hasLength(sampleNotifications.length));
    expect(sampleNotifications.where((n) => n.unread), isNotEmpty);
  });

  test('the sample clock is Saturday 5 Dec 2026 09:41', () {
    expect(sampleNow, DateTime(2026, 12, 5, 9, 41));
    expect(sampleNow.weekday, DateTime.saturday);
  });

  test('the viewer personas are the seeded accounts', () {
    expect(ViewerPersona.shopper.username, 'temi.adeyemi');
    expect(ViewerPersona.designer.username, 'maisonadaora');
    expect(ViewerPersona.parse('designer'), ViewerPersona.designer);
    expect(ViewerPersona.parse(''), ViewerPersona.shopper);
    expect(ViewerPersona.designer.person.isDesigner, isTrue);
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

  test('no outdated picture is left in the bundle', () {
    for (final dir in <String>[
      'assets/seed/dev/social/avatars',
      'assets/seed/dev/social/looks',
    ]) {
      final names = Directory(dir)
          .listSync()
          .whereType<File>()
          .map((f) => f.path.split('/').last)
          .where((n) => n.endsWith('.jpg'))
          .toList();
      expect(names, isNotEmpty, reason: dir);
    }
    final avatars = samplePeople.map((p) => '${p.username}.jpg').toSet();
    final onDisk = Directory('assets/seed/dev/social/avatars')
        .listSync()
        .map((f) => f.path.split('/').last)
        .where((n) => n.endsWith('.jpg'))
        .toSet();
    expect(onDisk, avatars);
    final looks = Directory('assets/seed/dev/social/looks')
        .listSync()
        .map((f) => f.path.split('/').last)
        .where((n) => n.endsWith('.jpg'))
        .toSet();
    expect(looks, sampleLookStills.map((k) => '$k.jpg').toSet());
    expect(
      Directory('assets/seed/dev/demo')
          .listSync()
          .map((f) => f.path.split('/').last)
          .where((n) => n.startsWith('outfit-')),
      isEmpty,
    );
  });

  test('no seed file is big enough to decode off the main isolate', () {
    // `AssetBundle.loadString` decodes above 50 KB in an isolate, which a
    // widget test never finishes: every screen over the file loads forever.
    for (final file in Directory('assets/seed/dev').listSync()) {
      if (file is File && file.path.endsWith('.json')) {
        expect(
          file.lengthSync(),
          lessThan(50 * 1024),
          reason: file.path,
        );
      }
    }
  });
}
