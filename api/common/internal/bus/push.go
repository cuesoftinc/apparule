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
	// Handles reports whether Process would act on raw; false for a type the
	// lane has no handler for or that belongs on another topic.
	Handles(raw []byte) bool
}

// Hold keeps a message a route refused: it publishes data with attrs to the
// dead-letter topic, whose hold subscription is never pulled, and returns the
// held copy's message ID once Pub/Sub has accepted it. Only then may the push
// be acknowledged; an error leaves it to Pub/Sub to redeliver.
type Hold func(ctx context.Context, data []byte, attrs map[string]string) (string, error)

// Reasons a push is refused, as the held copy's refused_reason attribute.
const (
	ReasonRoute   = "route"    // the route does not take this type (Only, Refuse)
	ReasonNotOurs = "not_ours" // the lane has no handler for the type, or it belongs on another topic
)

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
	// Hold keeps every refused message (a type the route does not take, one the
	// lane does not handle, an unreadable envelope) on the dead-letter hold, so
	// it can be replayed instead of lost. Without it a refusal answers 503, so
	// Pub/Sub redelivers and finally dead-letters it by the subscription's own
	// policy: a refused message is never acknowledged and dropped.
	Hold Hold
	// Keep, when set, readies a refused message for the hold before it is held
	// (KeepData with the service's storage): its claim check is copied to held/
	// and the held copy points at it. Without it the message is held as it came
	// (held_data pending), for the hold sweep to copy.
	Keep func(ctx context.Context, raw []byte) ([]byte, string, error)
}

// allows reports whether the route may hand on an envelope of type event.
func (p *Push) allows(event string) bool {
	if len(p.Only) > 0 && !slices.Contains(p.Only, event) {
		return false
	}
	return !slices.Contains(p.Refuse, event)
}

// EnvelopeType is the `type` inside an envelope ("" when unreadable).
func EnvelopeType(raw []byte) string { return envelopeType(raw) }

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
		w.WriteHeader(p.hold(r, &body, event, ReasonRoute))
		return
	}
	if !p.Processor.Handles(body.Message.Data) {
		event := envelopeType(body.Message.Data)
		slog.WarnContext(r.Context(), "push message is not ours; acknowledging", "message_id", body.Message.MessageID, "type", event,
			"route", r.URL.Path, "subscription", body.Subscription)
		w.WriteHeader(p.hold(r, &body, event, ReasonNotOurs))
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

// hold keeps a refused push on the dead-letter hold and returns the status to
// answer: 204 once it is held, 503 (redeliver) when it could not be kept. The
// held copy carries the original data and attributes unchanged, plus why and
// where it was refused; the log lines name IDs, the type and the route only,
// never the body.
func (p *Push) hold(r *http.Request, body *pushBody, event, reason string) int {
	ctx := r.Context()
	if p.Hold == nil {
		slog.ErrorContext(ctx, "refused message not kept; redelivering", "message_id", body.Message.MessageID, "type", event,
			"route", r.URL.Path, "reason", reason, "error", "no hold configured")
		return http.StatusServiceUnavailable
	}
	data, state := body.Message.Data, HeldPending
	if p.Keep != nil {
		kept, s, err := p.Keep(ctx, data)
		if err != nil {
			// message_id finds it with the jobs too (refused_message_id), until the sweep names it.
			slog.WarnContext(ctx, "refused message data not copied; the hold sweep copies it", "message_id", body.Message.MessageID, "type", event,
				"route", r.URL.Path, "error", err)
		} else {
			data, state = kept, s
		}
	}
	attrs := make(map[string]string, len(body.Message.Attributes)+6)
	for k, v := range body.Message.Attributes {
		attrs[k] = v
	}
	// The hold sets these itself; a sender's own (forged, or left from an earlier hold) never carry over.
	delete(attrs, "held_from")
	delete(attrs, HeldDataAttr)
	attrs["refused_reason"] = reason
	attrs["refused_route"] = r.URL.Path
	attrs["refused_subscription"] = body.Subscription
	attrs["refused_message_id"] = body.Message.MessageID
	attrs["refused_type"] = event
	attrs[HeldDataAttr] = state
	held, err := p.Hold(ctx, data, attrs)
	if err != nil {
		slog.ErrorContext(ctx, "refused message not kept; redelivering", "message_id", body.Message.MessageID, "type", event,
			"route", r.URL.Path, "reason", reason, "error", err)
		return http.StatusServiceUnavailable
	}
	slog.WarnContext(ctx, "refused message kept for replay", "held_id", held, "message_id", body.Message.MessageID, "type", event,
		"route", r.URL.Path, "reason", reason, "subscription", body.Subscription, HeldDataAttr, state)
	switch state {
	case HeldMissing:
		slog.WarnContext(ctx, "held message data already gone; handle by hand", "held_id", held, "type", event, "route", r.URL.Path,
			HeldDataAttr, HeldMissing)
	case HeldPointer:
		slog.WarnContext(ctx, "held message keeps only its pointer; handle it the same day", "held_id", held, "type", event,
			"route", r.URL.Path, HeldDataAttr, HeldPointer)
	}
	return http.StatusNoContent
}
