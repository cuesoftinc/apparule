package main

import (
	"context"

	"github.com/cuesoftinc/apparule/api/common/internal/bus"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/router"
)

// pushRoutes serves the Pub/Sub push subscriptions of common's three lanes
// (apparule-common-uploads, -results and -requests). Each call must carry an ID
// token for audience from one of invokers (the push service account); slots
// bounds the handlers running at once, and flush publishes the outbox rows a
// handled message queued.
func pushRoutes(v handler.Verifier, audience string, invokers []string, lanes map[string]*kafka.Consumer, slots bus.Slots, flush func(context.Context)) []router.Internal {
	guard := handler.InternalGuard(v, audience, invokers)
	push := func(topic string) *bus.Push {
		return &bus.Push{Topic: topic, Processor: lanes[topic], Slots: slots, Flush: flush}
	}
	return []router.Internal{
		{Pattern: "POST /internal/pubsub/uploads", Handler: guard(push(kafka.TopicUploads))},
		{Pattern: "POST /internal/pubsub/results", Handler: guard(push(kafka.TopicResults))},
		{Pattern: "POST /internal/pubsub/requests", Handler: guard(push(kafka.TopicRequests))},
	}
}
