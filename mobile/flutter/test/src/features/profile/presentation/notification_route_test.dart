import 'package:apparule/src/features/profile/domain/app_notification.dart';
import 'package:apparule/src/features/profile/presentation/notification_route.dart';
import 'package:apparule/src/routing/routes.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

/// The CLASS 7 lock: notificationRoute is EXHAUSTIVE over
/// NotificationKind — every kind is pinned to its destination route
/// TYPE and payload here, so `payout` can never silently ride a
/// grouping getter into OrderDetail again (D21). A new kind fails the
/// switch at compile time and this table at review time.
void main() {
  AppNotification notification(NotificationKind kind) => AppNotification(
    id: 'ntf-test',
    kind: kind,
    payloadRef: kind.isOrderKind ? 'ord-1033' : 'post-ytc-ankara-bomber',
    text: 'test',
    actorUsername: 'maisonadaora',
    createdAt: DateTime.utc(2026, 7, 22, 12),
  );

  test('every kind maps to its ratified destination — exhaustively', () {
    // One entry per kind; the exhaustive switch inside notificationRoute
    // guarantees no kind is missing from THIS table either.
    final expectations = <NotificationKind, void Function(GoRouteData)>{
      NotificationKind.quote: (route) {
        route as OrderDetailRoute;
        expect(route.id, 'ord-1033');
      },
      NotificationKind.statusChange: (route) {
        route as OrderDetailRoute;
        expect(route.id, 'ord-1033');
      },
      // D21: payout lands on C14 earnings, NEVER OrderDetail.
      NotificationKind.payout: (route) {
        expect(route, isA<EarningsRoute>());
        expect(route, isNot(isA<OrderDetailRoute>()));
      },
      // Payouts turning on opens the payout screen.
      NotificationKind.payoutReady: (route) {
        expect(route, isA<PayoutAccountRoute>());
      },
      NotificationKind.follow: (route) {
        route as PublicProfileRoute;
        expect(route.username, 'maisonadaora');
      },
      NotificationKind.comment: (route) {
        route as PostDetailRoute;
        expect(route.id, 'post-ytc-ankara-bomber');
      },
      NotificationKind.like: (route) {
        route as PostDetailRoute;
        expect(route.id, 'post-ytc-ankara-bomber');
      },
      // The messaging kinds open the chat the payload names.
      for (final kind in <NotificationKind>[
        NotificationKind.storyReply,
        NotificationKind.message,
        NotificationKind.messageRequest,
      ])
        kind: (route) {
          route as ChatRoute;
          expect(route.id, 'post-ytc-ankara-bomber');
        },
      NotificationKind.eventReminder: (route) {
        route as EventRoute;
        expect(route.id, 'post-ytc-ankara-bomber');
      },
      NotificationKind.liveStarted: (route) {
        route as LiveViewerRoute;
        expect(route.id, 'post-ytc-ankara-bomber');
      },
      // The ad kinds open the campaign the payload names.
      for (final kind in <NotificationKind>[
        NotificationKind.adReview,
        NotificationKind.adBudgetUsed,
        NotificationKind.adEnded,
      ])
        kind: (route) {
          route as AdsCampaignRoute;
          expect(route.id, 'post-ytc-ankara-bomber');
        },
      // A parent's answer, or an expired link, opens Parent Approval.
      for (final kind in <NotificationKind>[
        NotificationKind.parentConsentApproved,
        NotificationKind.parentConsentDeclined,
        NotificationKind.parentConsentExpired,
      ])
        kind: (route) => expect(route, isA<ParentApprovalRoute>()),
      // A designer's request or stop opens Measurement Sharing (R5).
      for (final kind in <NotificationKind>[
        NotificationKind.measurementShareRequest,
        NotificationKind.measurementShareRevoked,
      ])
        kind: (route) => expect(route, isA<MeasurementSharingRoute>()),
      // A shop customer's answer to a consent link opens that client.
      NotificationKind.clientConsent: (route) {
        route as ClientRoute;
        expect(route.id, 'post-ytc-ankara-bomber');
      },
      // A report decision opens Help and Support.
      NotificationKind.reportUpdate: (route) {
        expect(route, isA<HelpSupportRoute>());
      },
      // A wholesale order, or its answer, opens the order; a sample request,
      // or its answer, opens the request.
      for (final kind in <NotificationKind>[
        NotificationKind.wholesaleOrder,
        NotificationKind.wholesaleOrderDecision,
      ])
        kind: (route) {
          route as WholesaleOrderRoute;
          expect(route.id, 'post-ytc-ankara-bomber');
        },
      for (final kind in <NotificationKind>[
        NotificationKind.sampleRequest,
        NotificationKind.sampleDecision,
      ])
        kind: (route) {
          route as SampleRequestRoute;
          expect(route.id, 'post-ytc-ankara-bomber');
        },
      // A try-on made after the shopper left opens Try On for the post.
      NotificationKind.tryOnReady: (route) {
        route as TryOnRoute;
        expect(route.postId, 'post-ytc-ankara-bomber');
      },
    };

    expect(
      expectations.keys,
      containsAll(NotificationKind.values),
      reason: 'the expectation table must stay exhaustive',
    );
    for (final entry in expectations.entries) {
      entry.value(notificationRoute(notification(entry.key)));
    }
  });
}
