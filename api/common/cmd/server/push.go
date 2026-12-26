package main

import (
	"context"

	"github.com/cuesoftinc/apparule/api/common/internal/bus"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/router"
)

// commerceMoney are commerce's money events: a payment outcome marks an order
// paid and books the ledger, and a campaign state turns a paid ad on or off.
// Only commerce's own topic carries them, together, so an ad charge's outcome
// and the campaign state after it (same key, the campaign) stay in order.
var commerceMoney = []string{kafka.EventPaymentsOutcome, kafka.EventAdsCampaignState}

// pushRoutes serves the Pub/Sub push subscriptions of common's three lanes
// (apparule-common-uploads, -results and -requests) and of commerce's money
// events (apparule-common-payments). On Pub/Sub those move to their own topic,
// which only commerce may publish to; the payments route takes nothing else.
// Phase 1: the results route, whose topic every worker may publish to, still
// handles them (an older commerce may still send them there) but logs each one
// at WARN; phase 2 makes it refuse them once that count has stayed at zero.
// Both hand on to the results lane's routine, as on Kafka. Each call must carry an ID
// token for audience from one of invokers (the push service account); slots
// bounds the handlers running at once, and flush publishes the outbox rows a
// handled message queued.
// hold keeps every message a route refuses (bus.Push.Hold), after keep copies its
// claim check beside the hold (bus.KeepData); a nil hold answers 503 so
// Pub/Sub redelivers and dead-letters it by the subscription's policy.
func pushRoutes(v handler.Verifier, audience string, invokers []string, lanes map[string]*kafka.Consumer, slots bus.Slots, flush func(context.Context), hold bus.Hold, keep func(context.Context, []byte) ([]byte, string, error)) []router.Internal {
	guard := handler.InternalGuard(v, audience, invokers)
	push := func(topic string) *bus.Push {
		return &bus.Push{Topic: topic, Processor: lanes[topic], Slots: slots, Flush: flush, Hold: hold, Keep: keep}
	}
	results := push(kafka.TopicResults)
	results.Watch, results.Warning = commerceMoney, "commerce money event on the shared results route"
	payments := push(kafka.TopicResults)
	payments.Only, payments.Refusal = commerceMoney, "event refused on the commerce money route"
	return []router.Internal{
		{Pattern: "POST /internal/pubsub/uploads", Handler: guard(push(kafka.TopicUploads))},
		{Pattern: "POST /internal/pubsub/results", Handler: guard(results)},
		{Pattern: "POST /internal/pubsub/requests", Handler: guard(push(kafka.TopicRequests))},
		{Pattern: "POST /internal/pubsub/payments", Handler: guard(payments)},
	}
}
