package bus

import (
	"context"
	"encoding/json"
	"io"
	"log/slog"
	"net/http"
	"slices"
	"time"
)

// maxPushBody bounds a push request: envelopes are a pointer plus a few
// fields, far under this.
const maxPushBody = 1 << 20

// flushTimeout bounds publishing the outbox rows a push handled.
const flushTimeout = 30 * time.Second

// Processor is the one per-message routine both buses run: kafka.Consumer.Process.
type Processor interface {
	Process(ctx context.Context, raw []byte, attrs ...any) bool
}

// pushBody is the Pub/Sub push format: the message with its data base64
// encoded (which encoding/json decodes into Data).
type pushBody struct {
	Message struct {
		Data       []byte            `json:"data"`
		Attributes map[string]string `json:"attributes"`
		MessageID  string            `json:"messageId"`
	} `json:"message"`
	Subscription    string `json:"subscription"`
	DeliveryAttempt int    `json:"deliveryAttempt"`
}

// Slots bounds how many push handlers run at once in one instance, so push
// fan-in stays inside the instance's Postgres connection budget whatever Cloud
// Run's request concurrency is. One Slots is shared by every push route.
type Slots chan struct{}

// NewSlots allows n handlers at once.
func NewSlots(n int) Slots { return make(Slots, max(n, 1)) }

// Push serves one push subscription: it decodes the request and hands the
// envelope to the lane's Processor, the same routine the Kafka consumer runs.
// It answers 204 (ack) wherever Kafka would have committed the offset,
// including a body no redelivery can fix, and 503 only where Kafka would not:
// the context ended mid-work, or before a slot freed. The caller guards the
// route (handler.InternalGuard).
type Push struct {
	Topic     string
	Processor Processor
	// Slots, when set, limits the handlers running at once; a push waits for a
	// slot no longer than its request lasts.
	Slots Slots
	// Flush publishes the outbox rows the handler queued, before the answer,
	// while the instance still has CPU (request-based CPU); optional.
	Flush func(context.Context)
	// Only, when set, lists the only envelope types this route may hand on;
	// Refuse lists types it never hands on. Both are read from the envelope
	// itself (the type the Processor acts on), never from the attributes. A
	// route on a topic that only one account may publish to uses Only; a
	// shared topic uses Refuse for the types that belong on such a topic. A
	// refused message is acked, as redelivery cannot change its type, and
	// logged once as Refusal (never with its body).
	Only, Refuse []string
	Refusal      string
	// Watch lists types this route still hands on but should no longer see:
	// each one is logged once as Warning (never with its body), so the count
	// can reach zero before the route moves the type to Refuse.
	Watch   []string
	Warning string
}

// allows reports whether the route may hand on an envelope of type event.
func (p *Push) allows(event string) bool {
	if len(p.Only) > 0 && !slices.Contains(p.Only, event) {
		return false
	}
	return !slices.Contains(p.Refuse, event)
}

// envelopeType is the type of an envelope, "" when unreadable (the same
// peek the Kafka consumer does before anything else).
func envelopeType(raw []byte) string {
	var head struct {
		Type string `json:"type"`
	}
	_ = json.Unmarshal(raw, &head)
	return head.Type
}

func (p *Push) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	raw, err := io.ReadAll(http.MaxBytesReader(w, r.Body, maxPushBody))
	var body pushBody
	if err == nil {
		err = json.Unmarshal(raw, &body)
	}
	if err != nil || len(body.Message.Data) == 0 {
		// Redelivery cannot fix it; Kafka would drop it too. Never log the body.
		slog.ErrorContext(r.Context(), "dropping unreadable push", "topic", p.Topic, "subscription", body.Subscription, "error", err)
		w.WriteHeader(http.StatusNoContent)
		return
	}
	if event := envelopeType(body.Message.Data); !p.allows(event) {
		refusal := p.Refusal
		if refusal == "" {
			refusal = "event refused on this push route"
		}
		slog.ErrorContext(r.Context(), refusal, "message_id", body.Message.MessageID, "type", event, "route", r.URL.Path,
			"topic", p.Topic, "subscription", body.Subscription)
		w.WriteHeader(http.StatusNoContent)
		return
	}
	if event := envelopeType(body.Message.Data); slices.Contains(p.Watch, event) {
		warning := p.Warning
		if warning == "" {
			warning = "event on a push route it is moving off"
		}
		slog.WarnContext(r.Context(), warning, "message_id", body.Message.MessageID, "type", event, "route", r.URL.Path,
			"subscription", body.Subscription)
	}
	if p.Slots != nil {
		select {
		case p.Slots <- struct{}{}:
			defer func() { <-p.Slots }()
		case <-r.Context().Done():
			w.WriteHeader(http.StatusServiceUnavailable)
			return
		}
	}
	if !p.Processor.Process(r.Context(), body.Message.Data, "message_id", body.Message.MessageID,
		"subscription", body.Subscription, "delivery_attempt", body.DeliveryAttempt) {
		w.WriteHeader(http.StatusServiceUnavailable)
		return
	}
	if p.Flush != nil {
		fctx, cancel := context.WithTimeout(context.WithoutCancel(r.Context()), flushTimeout)
		p.Flush(fctx)
		cancel()
	}
	w.WriteHeader(http.StatusNoContent)
}
