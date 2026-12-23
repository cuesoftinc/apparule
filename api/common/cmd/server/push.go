package main

import (
	"context"

	"github.com/cuesoftinc/apparule/api/common/internal/bus"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/router"
)

// paymentOutcomes are the envelope types only commerce's own topic carries.
var paymentOutcomes = []string{kafka.EventPaymentsOutcome}

// pushRoutes serves the Pub/Sub push subscriptions of common's three lanes
// (apparule-common-uploads, -results and -requests) and of payment outcomes
// (apparule-common-payments). Payment outcomes mark orders paid and book the
// ledger, so on Pub/Sub they move to their own topic, which only commerce may
// publish to; the payments route takes nothing else. Phase 1: the results
// route, whose topic every worker may publish to, still handles them (an older
// commerce may still send them there) but logs each one at WARN; phase 2 makes
// it refuse them once that count has stayed at zero. Both hand on to the
// results lane's routine, as on Kafka. Each call must carry an ID
// token for audience from one of invokers (the push service account); slots
// bounds the handlers running at once, and flush publishes the outbox rows a
// handled message queued.
func pushRoutes(v handler.Verifier, audience string, invokers []string, lanes map[string]*kafka.Consumer, slots bus.Slots, flush func(context.Context)) []router.Internal {
	guard := handler.InternalGuard(v, audience, invokers)
	push := func(topic string) *bus.Push {
		return &bus.Push{Topic: topic, Processor: lanes[topic], Slots: slots, Flush: flush}
	}
	results := push(kafka.TopicResults)
	results.Watch, results.Warning = paymentOutcomes, "payment outcome on the shared results route"
	payments := push(kafka.TopicResults)
	payments.Only, payments.Refusal = paymentOutcomes, "event refused on the payment outcomes route"
	return []router.Internal{
		{Pattern: "POST /internal/pubsub/uploads", Handler: guard(push(kafka.TopicUploads))},
		{Pattern: "POST /internal/pubsub/results", Handler: guard(results)},
		{Pattern: "POST /internal/pubsub/requests", Handler: guard(push(kafka.TopicRequests))},
		{Pattern: "POST /internal/pubsub/payments", Handler: guard(payments)},
	}
}
