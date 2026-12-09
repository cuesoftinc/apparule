import 'package:apparule/src/core/data/api_errors.dart';
import 'package:apparule/src/features/live_events/data/live_repository_fake.dart';
import 'package:apparule/src/features/live_events/domain/live_event.dart';
import 'package:flutter_test/flutter_test.dart';

/// The in-memory event repository answers every organiser call of the
/// contract: drafts and publishing, tiers, test-mode checkout, tickets and
/// invites.
void main() {
  final starts = DateTime.now().add(const Duration(days: 20));

  group('my events', () {
    test("a draft is the host's: not listed, then published", () async {
      final repo = EventRepositoryFake(viewer: 'maisonadaora');
      final draft = await repo.create(
        title: 'Draft Show',
        startsAt: starts,
        venue: 'Hall',
        city: 'Lagos',
        publish: false,
      );
      expect(draft.status, EventStatus.draft);
      expect((await repo.events()).map((e) => e.id), isNot(contains(draft.id)));
      expect((await repo.myEvents()).map((e) => e.id), contains(draft.id));

      final published = await repo.publish(draft.id);
      expect(published.status, EventStatus.upcoming);
      expect((await repo.events()).map((e) => e.id), contains(draft.id));
    });

    test('update edits an own event, cancel hides it, drafts delete', () async {
      final repo = EventRepositoryFake(viewer: 'maisonadaora');
      final made = await repo.create(
        title: 'First',
        startsAt: starts,
        venue: 'Hall',
        city: 'Lagos',
      );
      final edited = await repo.update(
        made.id,
        title: 'Second',
        startsAt: starts,
        venue: 'Court',
        city: 'Abuja',
      );
      expect(edited.title, 'Second');
      expect(edited.place, 'Court, Abuja');

      final cancelled = await repo.cancel(made.id);
      expect(cancelled.status, EventStatus.cancelled);
      expect((await repo.events()).map((e) => e.id), isNot(contains(made.id)));
      expect(
        () => repo.cancel(made.id),
        throwsA(
          isA<ApiFailure>().having((e) => e.code, 'code', 'event_cancelled'),
        ),
      );

      final draft = await repo.create(
        title: 'Gone',
        startsAt: starts,
        venue: 'Hall',
        city: 'Lagos',
        publish: false,
      );
      await repo.deleteDraft(draft.id);
      expect(
        (await repo.myEvents()).map((e) => e.id),
        isNot(contains(draft.id)),
      );
      expect(
        () => repo.deleteDraft(made.id),
        throwsA(
          isA<ApiFailure>().having((e) => e.code, 'code', 'event_not_draft'),
        ),
      );
    });

    test('another account cannot change an event', () async {
      final repo = EventRepositoryFake();
      expect(
        () => repo.cancel('evt-bridal-runway'),
        throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 404)),
      );
    });
  });

  group('tickets', () {
    test('events read what they sell and the cheapest price', () async {
      final repo = EventRepositoryFake();
      final bridal = await repo.event('evt-bridal-runway');
      expect(bridal.ticketing?.fromMinor, 2500);
      expect(bridal.ticketing?.soldOut, isFalse);
      final free = await repo.event('evt-afw-showcase');
      expect(free.ticketing?.isFree, isTrue);
      expect((await repo.event('evt-afw-bridal')).ticketing, isNull);
    });

    test(
      'the host adds, edits and removes a tier; a sold tier is kept',
      () async {
        final repo = EventRepositoryFake(viewer: 'maisonadaora');
        final tier = await repo.createTier(
          'evt-bridal-runway',
          name: 'Balcony',
          priceMinor: 1500,
          currency: 'GBP',
          quantity: 10,
        );
        expect(tier.remaining, 10);
        final edited = await repo.updateTier(
          tier.id,
          name: 'Balcony Plus',
          priceMinor: 1800,
          quantity: 12,
        );
        expect(edited.name, 'Balcony Plus');
        await repo.deleteTier(tier.id);
        expect(
          (await repo.ticketTiers('evt-bridal-runway')).map((t) => t.id),
          isNot(contains(tier.id)),
        );

        final buyer = EventRepositoryFake(viewer: 'maisonadaora');
        final paid = await buyer.checkout(
          'evt-bridal-runway',
          tierId: 'tier-bridal-general',
          quantity: 2,
        );
        await buyer.verifyPayment(paid.order.id);
        expect(
          () => buyer.deleteTier('tier-bridal-general'),
          throwsA(isA<ApiFailure>().having((e) => e.code, 'code', 'tier_sold')),
        );
        expect(
          () => buyer.updateTier(
            'tier-bridal-general',
            name: 'General',
            priceMinor: 100,
            quantity: 100,
          ),
          throwsA(isA<ApiFailure>()),
        );
      },
    );

    test(
      'a free tier is paid at once with codes; a priced tier waits',
      () async {
        final repo = EventRepositoryFake();
        final free = await repo.checkout(
          'evt-afw-showcase',
          tierId: 'tier-afw-free',
          quantity: 2,
        );
        expect(free.settled, isTrue);
        expect(free.testMode, isTrue);
        expect(await repo.myTickets(), hasLength(2));

        final priced = await repo.checkout(
          'evt-bridal-runway',
          tierId: 'tier-bridal-general',
          quantity: 1,
        );
        expect(priced.settled, isFalse);
        expect(priced.order.amountMinor, 2500);
        expect(await repo.myTickets(), hasLength(2));

        final verified = await repo.verifyPayment(priced.order.id);
        expect(verified.order.status, TicketOrderStatus.paid);
        expect(verified.tickets, hasLength(1));
        final mine = await repo.myTickets();
        expect(mine, hasLength(3));
        expect(mine.map((t) => t.ticket.code).toSet(), hasLength(3));
        // Verifying twice takes the seat once.
        await repo.verifyPayment(priced.order.id);
        final tiers = await repo.ticketTiers('evt-bridal-runway');
        expect(tiers.firstWhere((t) => t.id == 'tier-bridal-general').sold, 1);
      },
    );

    test('overselling and bad quantities are refused', () async {
      final repo = EventRepositoryFake(viewer: 'maisonadaora');
      await repo.createTier(
        'evt-bridal-runway',
        name: 'Two Only',
        priceMinor: 0,
        currency: 'GBP',
        quantity: 2,
      );
      final tier = (await repo.ticketTiers('evt-bridal-runway')).firstWhere(
        (t) => t.name == 'Two Only',
      );
      expect(
        () => repo.checkout('evt-bridal-runway', tierId: tier.id, quantity: 3),
        throwsA(isA<ApiFailure>().having((e) => e.code, 'code', 'sold_out')),
      );
      expect(
        () => repo.checkout('evt-bridal-runway', tierId: tier.id, quantity: 7),
        throwsA(isA<ApiFailure>()),
      );
      await repo.checkout('evt-bridal-runway', tierId: tier.id, quantity: 2);
      final read = await repo.event('evt-bridal-runway');
      expect(read.ticketing?.soldOut, isFalse);
      expect((await repo.sales('evt-bridal-runway')).sold, 2);
    });

    test('sales sum what was paid by tier', () async {
      final repo = EventRepositoryFake(viewer: 'maisonadaora');
      final order = await repo.checkout(
        'evt-bridal-runway',
        tierId: 'tier-bridal-vip',
        quantity: 2,
      );
      await repo.verifyPayment(order.order.id);
      final sales = await repo.sales('evt-bridal-runway');
      expect(sales.sold, 2);
      expect(sales.grossMinor, 12000);
      expect(sales.byTier.firstWhere((t) => t.name == 'Front Row').sold, 2);
    });
  });

  group('invites', () {
    test('the host invites a designer who accepts into the line-up', () async {
      final host = EventRepositoryFake(viewer: 'maisonadaora');
      final invite = await host.inviteDesigner(
        'evt-bridal-runway',
        username: 'aisha.garba.atelier',
        message: 'Open the show',
      );
      expect(invite.state, InviteState.pending);
      expect(
        () => host.inviteDesigner(
          'evt-bridal-runway',
          username: 'aisha.garba.atelier',
        ),
        throwsA(isA<ApiFailure>().having((e) => e.code, 'code', 'duplicate')),
      );
      expect(
        () =>
            host.inviteDesigner('evt-bridal-runway', username: 'temi.adeyemi'),
        throwsA(isA<ApiFailure>()),
      );
      expect(await host.eventInvites('evt-bridal-runway'), hasLength(1));
    });

    test('the invitee reads, accepts once and joins the line-up', () async {
      final invitee = EventRepositoryFake(viewer: 'maisonadaora');
      final seeded = (await invitee.myInvites()).single;
      expect(seeded.state, InviteState.pending);
      expect(seeded.event?.id, 'evt-afw-showcase');
      expect((await invitee.event('evt-afw-showcase')).myInvite?.id, seeded.id);

      final accepted = await invitee.acceptInvite(seeded.id);
      expect(accepted.state, InviteState.accepted);
      final event = await invitee.event('evt-afw-showcase');
      expect(event.lineup.map((p) => p.username), <String>['maisonadaora']);
      expect(event.myInvite?.state, InviteState.accepted);
      expect(
        () => invitee.declineInvite(seeded.id),
        throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 409)),
      );
      expect(await invitee.myInvites(state: InviteState.pending), isEmpty);
    });

    test('the host withdraws a pending invite only', () async {
      final host = EventRepositoryFake(viewer: 'maisonadaora');
      final invite = await host.inviteDesigner(
        'evt-bridal-runway',
        username: 'aisha.garba.atelier',
      );
      await host.withdrawInvite(invite.id);
      final listed = await host.eventInvites('evt-bridal-runway');
      expect(listed.single.state, InviteState.withdrawn);
      expect(
        () => host.withdrawInvite(invite.id),
        throwsA(isA<ApiFailure>().having((e) => e.status, 'status', 409)),
      );
    });
  });
}
