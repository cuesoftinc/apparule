import 'dart:convert';

import 'package:apparule/src/features/live_events/data/live_json.dart';
import 'package:apparule/src/features/live_events/data/live_repository_api.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../../../helpers/recording_dio.dart';

Map<String, Object?> _person(String username, {bool designer = true}) => {
  'id': 'id-$username',
  'username': username,
  'display_name': 'Name $username',
  'avatar_url': 'https://cdn.example.com/$username.jpg',
  'is_designer': designer,
};

Map<String, Object?> _tier(String id, {int sold = 0}) => {
  'id': id,
  'event_id': 'e1',
  'name': 'General',
  'price_minor': 2500,
  'currency': 'USD',
  'quantity': 10,
  'sold': sold,
  'remaining': 10 - sold,
};

Map<String, Object?> _order(String status) => {
  'id': 'o1',
  'status': status,
  'quantity': 2,
  'amount_minor': 5000,
  'currency': 'USD',
  'reference': 'ref-1',
  'tier': _tier('t1'),
};

Map<String, Object?> _summary() => {
  'id': 'e1',
  'title': 'Night Market',
  'starts_at': '2026-12-20T19:00:00Z',
  'cover_url': 'https://cdn.example.com/e1.jpg',
  'host': _person('kola'),
};

void main() {
  group('event JSON', () {
    test('reads ticketing, line-up, my invite and the draft status', () {
      final event = eventFromJson({
        'id': 'e1',
        'title': 'Night Market',
        'starts_at': '2026-12-20T19:00:00Z',
        'ends_at': '2999-12-20T22:00:00Z',
        'status': 'draft',
        'host': _person('kola', designer: false),
        'is_host': true,
        'ticketing': {
          'from_minor': 0,
          'currency': 'USD',
          'sold_out': true,
          'has_tiers': true,
        },
        'lineup': [_person('aisha'), _person('iyabo')],
        'my_invite': {'id': 'inv1', 'state': 'pending'},
      });
      expect(event.status, EventStatus.draft);
      expect(event.isHost, isTrue);
      expect(event.hostIsDesigner, isFalse);
      expect(event.ticketing?.isFree, isTrue);
      expect(event.ticketing?.soldOut, isTrue);
      expect(event.lineup.map((p) => p.username), <String>['aisha', 'iyabo']);
      expect(
        event.lineup.first.avatarAsset,
        'https://cdn.example.com/aisha.jpg',
      );
      expect(event.myInvite?.id, 'inv1');
      expect(event.myInvite?.state, InviteState.pending);
    });

    test('an event with none of them reads as selling nothing', () {
      final event = eventFromJson({
        'id': 'e2',
        'title': 'Plain',
        'starts_at': '2026-12-20T19:00:00Z',
        'ticketing': null,
        'my_invite': null,
      });
      expect(event.ticketing, isNull);
      expect(event.lineup, isEmpty);
      expect(event.myInvite, isNull);
    });

    test('tiers, orders, tickets, sales and invites parse', () {
      final tier = ticketTierFromJson(_tier('t1', sold: 4));
      expect((tier.remaining, tier.sold, tier.hasSales), (6, 4, true));
      final checkout = ticketCheckoutFromJson({
        'order': _order('pending'),
        'checkout': {
          'provider': 'stripe',
          'url': 'https://pay.example.com/c',
        },
        'tickets': [
          {'id': 'k9', 'code': 'APP-9'},
        ],
      });
      expect(checkout.settled, isFalse);
      expect(checkout.tickets.single.code, 'APP-9');
      expect(checkout.provider, 'stripe');
      expect(checkout.url, 'https://pay.example.com/c');
      expect(checkout.order.tier?.name, 'General');
      final mine = myTicketFromJson({
        'ticket': {'id': 'k1', 'code': 'APP-123'},
        'order': _order('paid'),
        'event': _summary(),
      });
      expect(mine.ticket.code, 'APP-123');
      expect(mine.event.title, 'Night Market');
      expect(mine.event.host?.username, 'kola');
      final sales = ticketSalesFromJson({
        'sold': 3,
        'gross_minor': 7500,
        'currency': 'USD',
        'by_tier': [
          {'tier': _tier('t1', sold: 3), 'sold': 3, 'gross_minor': 7500},
        ],
      });
      expect(sales.byTier.single.grossMinor, 7500);
      expect(sales.byTier.single.name, 'General');
      final invite = eventInviteFromJson({
        'id': 'i1',
        'state': 'accepted',
        'message': 'Join us',
        'created_at': '2026-12-01T10:00:00Z',
        'event': _summary(),
      });
      expect(invite.state, InviteState.accepted);
      expect(invite.event?.title, 'Night Market');
      expect(invite.message, 'Join us');
    });
  });

  group('EventRepositoryApi organiser calls', () {
    ResponseBody handle(RequestOptions o, String body) {
      Map<String, dynamic> sent() => jsonDecode(body) as Map<String, dynamic>;
      switch ('${o.method} ${o.path}') {
        case 'GET /api/v1/events/e1/ticket-tiers':
          return jsonReply(200, {
            'items': [_tier('t1')],
            'next_cursor': null,
          });
        case 'POST /api/v1/events/e1/ticket-tiers':
          expect(sent()['price_minor'], 1500);
          return jsonReply(201, _tier('t2'));
        case 'PATCH /api/v1/ticket-tiers/t1':
          return jsonReply(200, _tier('t1'));
        case 'DELETE /api/v1/ticket-tiers/t1':
          return ResponseBody.fromString('', 204);
        case 'POST /api/v1/events/e1/tickets/checkout':
          expect(o.headers['Idempotency-Key'], isNotNull);
          expect(sent(), {'tier_id': 't1', 'quantity': 2});
          return jsonReply(201, {
            'order': _order('pending'),
            'checkout': {'provider': 'paystack', 'url': null},
          });
        case 'POST /api/v1/ticket-orders/o1/verify-payment':
          expect(sent(), {'reference': 'ref-1'});
          return jsonReply(200, {
            'order': _order('paid'),
            'tickets': [
              {'id': 'k1', 'code': 'APP-1'},
              {'id': 'k2', 'code': 'APP-2'},
            ],
          });
        case 'GET /api/v1/me/tickets':
          return jsonReply(200, {
            'items': [
              {
                'ticket': {'id': 'k1', 'code': 'APP-1'},
                'order': _order('paid'),
                'event': _summary(),
              },
            ],
            'next_cursor': null,
          });
        case 'GET /api/v1/events/e1/sales':
          return jsonReply(200, {
            'sold': 2,
            'gross_minor': 5000,
            'currency': 'USD',
            'by_tier': <Object?>[],
          });
        case 'POST /api/v1/events/e1/invites':
          expect(sent(), {'username': 'aisha', 'message': 'Join'});
          return jsonReply(201, {
            'id': 'i1',
            'state': 'pending',
            'message': 'Join',
            'invitee': _person('aisha'),
          });
        case 'GET /api/v1/events/e1/invites':
          return jsonReply(200, {
            'items': [
              {'id': 'i1', 'state': 'declined', 'invitee': _person('aisha')},
            ],
            'next_cursor': null,
          });
        case 'DELETE /api/v1/event-invites/i1':
          return ResponseBody.fromString('', 204);
        case 'GET /api/v1/me/event-invites':
          return jsonReply(200, {
            'items': [
              {
                'id': 'i2',
                'state': 'pending',
                'message': 'Open the show',
                'event': _summary(),
                'created_at': '2026-12-01T10:00:00Z',
              },
            ],
            'next_cursor': null,
          });
        case 'POST /api/v1/event-invites/i2/accept':
          return jsonReply(200, {'id': 'i2', 'state': 'accepted'});
        case 'POST /api/v1/event-invites/i2/decline':
          return ResponseBody.fromString('', 204);
        case 'POST /api/v1/events':
          expect(sent()['kind'], 'runway_show');
          return jsonReply(201, {
            'id': 'e9',
            'title': 'Draft',
            'starts_at': '2026-12-20T19:00:00Z',
            'status': 'draft',
          });
        case 'PATCH /api/v1/events/e9':
          return jsonReply(200, {
            'id': 'e9',
            'title': 'Draft',
            'starts_at': '2026-12-20T19:00:00Z',
            'status': sent()['status'] ?? 'draft',
          });
        case 'DELETE /api/v1/events/e9':
          return ResponseBody.fromString('', 204);
      }
      return jsonReply(500, {'unexpected': '${o.method} ${o.path}'});
    }

    late RecordingDio rig;
    late EventRepositoryApi repo;
    setUp(() {
      rig = RecordingDio(handle);
      repo = EventRepositoryApi(dio: rig.dio);
    });

    test('tier calls', () async {
      expect((await repo.ticketTiers('e1')).single.priceMinor, 2500);
      final made = await repo.createTier(
        'e1',
        name: 'Late',
        priceMinor: 1500,
        currency: 'USD',
        quantity: 5,
      );
      expect(made.id, 't2');
      await repo.updateTier(
        't1',
        name: 'General',
        priceMinor: 2500,
        quantity: 10,
      );
      await repo.deleteTier('t1');
      expect((await repo.sales('e1')).sold, 2);
    });

    test('checkout then verify-payment answers the tickets', () async {
      final checkout = await repo.checkout('e1', tierId: 't1', quantity: 2);
      expect(checkout.provider, 'paystack');
      expect(checkout.url, isNull);
      final verified = await repo.verifyPayment(
        checkout.order.id,
        reference: checkout.order.reference,
      );
      expect(verified.order.status, TicketOrderStatus.paid);
      expect(verified.tickets.map((t) => t.code), <String>['APP-1', 'APP-2']);
      expect(
        (await repo.myTicketsPage()).items.single.event.title,
        'Night Market',
      );
    });

    test('invite calls', () async {
      final sent = await repo.inviteDesigner(
        'e1',
        username: 'aisha',
        message: 'Join',
      );
      expect(sent.invitee?.username, 'aisha');
      expect(
        (await repo.eventInvitesPage('e1')).items.single.state,
        InviteState.declined,
      );
      await repo.withdrawInvite('i1');
      final inbox = (await repo.myInvitesPage(
        state: InviteState.pending,
      )).items;
      expect(inbox.single.event?.host?.username, 'kola');
      expect(
        rig.requests.last.options.queryParameters['state'],
        'pending',
      );
      expect((await repo.acceptInvite('i2')).state, InviteState.accepted);
      expect((await repo.declineInvite('i2')).state, InviteState.declined);
    });

    test(
      'a draft is saved unpublished, then published, then removed',
      () async {
        final draft = await repo.create(
          title: 'Draft',
          startsAt: DateTime.utc(2026, 12, 20, 19),
          venue: 'Hall',
          city: 'Accra',
          publish: false,
        );
        expect(draft.status, EventStatus.draft);
        expect(
          rig.requests.where((r) => r.options.method == 'PATCH'),
          isEmpty,
        );
        final live = await repo.publish('e9');
        expect(live.status, EventStatus.upcoming);
        await repo.deleteDraft('e9');
      },
    );
  });
}
