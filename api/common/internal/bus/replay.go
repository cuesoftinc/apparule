package bus

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"strings"
	"time"

	"cloud.google.com/go/pubsub/v2"
	"cloud.google.com/go/pubsub/v2/apiv1/pubsubpb"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/storage"
)

// HoldSubscription is the dead-letter hold under PUBSUB_TOPIC_PREFIX: it keeps
// every refused or dead-lettered message for 7 days and nothing pulls it but
// an engineer's replay.
const HoldSubscription = "dead-letter-hold"

// ownTopic are the events that ride their own Pub/Sub topic rather than their
// lane's (commerce's money events, together so they stay in order).
var ownTopic = map[string]string{
	kafka.EventPaymentsOutcome:  "payments",
	kafka.EventAdsCampaignState: "payments",
}

// TopicSuffix is the topic, under PUBSUB_TOPIC_PREFIX, an event belongs on;
// "" for a type no topic carries.
func TopicSuffix(event string) string {
	if s, ok := ownTopic[event]; ok {
		return s
	}
	return laneTopic[kafka.TopicFor[event]]
}

// Held is one message on the hold, leased to this replay.
type Held struct {
	AckID, ID  string
	Data       []byte
	Attributes map[string]string
	Published  time.Time
}

// HeldStore is where held messages wait: Pull leases a batch, Ack removes one
// for good, Release hands leased ones back untouched.
type HeldStore interface {
	Pull(ctx context.Context) ([]Held, error)
	Ack(ctx context.Context, ackID string) error
	Release(ctx context.Context, ackIDs []string) error
}

// Republish publishes data with attrs to <prefix>-<suffix> and returns once
// Pub/Sub has accepted it.
type Republish func(ctx context.Context, suffix string, data []byte, attrs map[string]string) error

// pullRounds bounds how many batches (up to 100 each) a replay looks through.
const pullRounds = 100

// ErrNotHeld means no message with that ID is on the hold now: it was replayed
// already, it expired after 7 days, or another replay holds its lease.
var ErrNotHeld = errors.New("not on the hold: replayed already, expired (7 days), or leased by another replay or the 15-minute hold sweep (try again in a minute)")

// ErrUnvouched refuses to replay a message bound for a topic only one service
// may publish to (requests: common; uploads: the uploads service) when nothing
// proves that service sent it: the dead-letter topic is open to every worker,
// so a held command could be forged, and replaying it would publish it with
// the replayer's rights. A requests command is vouched for by a matching row in
// common's outbox (kept 7 days, as the hold).
var ErrUnvouched = errors.New("not replayed: nothing proves its topic's own publisher sent it (no matching outbox row)")

// ErrMoneyHeld refuses to replay a money event (payments.outcome,
// ads.campaign_state): only commerce may decide money, so its stored body is
// never published again by anyone else (a forged one on the dead-letter topic
// would otherwise reach the payments topic). Commerce decides it again: the
// payments sweep sends the stored payment event back to commerce once it has
// waited 10 minutes undecided, and `jobs resolve <held_id>` then removes the
// held copy once its outcome is applied.
var ErrMoneyHeld = errors.New("a money event is never replayed: the payments sweep has commerce decide it again; once applied, remove the held copy with jobs resolve")

// ErrNotApplied refuses to resolve a held money event whose outcome common
// has not applied yet: it stays held.
var ErrNotApplied = errors.New("its outcome is not applied yet; it stays on the hold")

// IsMoney reports whether event is one of commerce's money events.
func IsMoney(event string) bool { _, ok := ownTopic[event]; return ok }

// find leases the held message heldID. Every other message leased on the way
// keeps its lease until the search ends, so each pull reaches messages not
// yet seen, and all of them are then handed back at once, untouched.
func find(ctx context.Context, store HeldStore, heldID string) (Held, error) {
	var others []string
	defer func() {
		if len(others) == 0 {
			return
		}
		if err := store.Release(context.WithoutCancel(ctx), others); err != nil {
			slog.WarnContext(ctx, "held messages not released; they return when their lease ends", "count", len(others), "error", err)
		}
	}()
	// The exact held ID wins at once. An earlier ID (held_from, set when the
	// hold sweep held it again) or the refused message's own ID
	// (refused_message_id) is taken only when exactly one message answers to it:
	// neither attribute is vouched for, and a failed ack can leave two copies.
	var aliases []Held
	pick := func(chosen Held) Held {
		for _, a := range aliases {
			if a.AckID != chosen.AckID {
				others = append(others, a.AckID)
			}
		}
		return chosen
	}
	for round := 0; round < pullRounds; round++ {
		batch, err := store.Pull(ctx)
		if err != nil {
			for _, a := range aliases {
				others = append(others, a.AckID)
			}
			return Held{}, fmt.Errorf("pull the hold: %w", err)
		}
		if len(batch) == 0 {
			break
		}
		var exact *Held
		for i := range batch {
			switch {
			case batch[i].ID == heldID && exact == nil:
				exact = &batch[i]
			case batch[i].ID != heldID && (batch[i].Attributes["held_from"] == heldID || batch[i].Attributes["refused_message_id"] == heldID):
				aliases = append(aliases, batch[i])
			default:
				others = append(others, batch[i].AckID)
			}
		}
		if exact != nil {
			return pick(*exact), nil
		}
	}
	switch len(aliases) {
	case 0:
		return Held{}, ErrNotHeld
	case 1:
		return aliases[0], nil
	}
	ids := make([]string, len(aliases))
	for i, a := range aliases {
		ids[i] = a.ID
		others = append(others, a.AckID)
	}
	return Held{}, fmt.Errorf("%w: %s answer to %s; name one of them", ErrAmbiguous, strings.Join(ids, ", "), heldID)
}

// ErrAmbiguous refuses an ID that more than one held message answers to.
var ErrAmbiguous = errors.New("more than one held message answers to that id")

// Vouch reports whether the held message m was sent by its topic's own
// publisher (for a requests command: a matching row in common's outbox).
type Vouch func(ctx context.Context, m Held) (bool, error)

// Replay sends the held message heldID once more to the topic its type
// belongs on, with its original attributes, and only then removes it from the
// hold. Only what cannot raise anyone's rights is sent: a results message
// (every worker may publish there already), or a requests command vouch
// proves common sent. Anything else (a money event, an uploads message, an
// unvouched command, no topic for its type, the publish failing) stays held.
// Safe to repeat: the receivers keep one result per event, so a message
// replayed twice is applied once.
func Replay(ctx context.Context, store HeldStore, publish Republish, vouch Vouch, blobs Blobs, heldID string) (Held, error) {
	m, err := find(ctx, store, heldID)
	if err != nil {
		return Held{}, err
	}
	return m, replayOne(ctx, store, publish, vouch, blobs, m)
}

// ErrDataGone refuses to replay a message whose data is gone (a claim check
// past its day, never copied): nobody could read what was sent.
var ErrDataGone = errors.New("its data is gone (claim check expired and never copied): handle it by hand")

// Applied reports whether common has already applied what the held money
// event m says (its outcome stored, or a campaign state as new or newer).
type Applied func(ctx context.Context, m Held) (bool, error)

// Resolve removes the held money event heldID once applied says its outcome
// is in place: commerce decided it again and it reached common on its own
// route, so the held copy is spent. Anything else leaves it held.
func Resolve(ctx context.Context, store HeldStore, applied Applied, heldID string) (Held, error) {
	m, err := find(ctx, store, heldID)
	if err != nil {
		return Held{}, err
	}
	event := HeldType(m.Data)
	if !IsMoney(event) {
		_ = store.Release(ctx, []string{m.AckID})
		return m, fmt.Errorf("held message %s has type %q, not a money event: send it again with jobs replay", m.ID, event)
	}
	ok, err := applied(ctx, m)
	if err != nil {
		_ = store.Release(ctx, []string{m.AckID})
		return m, fmt.Errorf("check held message %s: %w; left on the hold", m.ID, err)
	}
	if !ok {
		_ = store.Release(ctx, []string{m.AckID})
		return m, fmt.Errorf("held message %s (%s): %w", m.ID, event, ErrNotApplied)
	}
	if err := store.Ack(ctx, m.AckID); err != nil {
		return m, fmt.Errorf("held message %s is applied but still on the hold (%w): resolving it again is safe", m.ID, err)
	}
	slog.InfoContext(ctx, "held money event resolved", "held_id", m.ID, "type", event,
		"refused_route", m.Attributes["refused_route"])
	return m, nil
}

// Discard removes one held message a person has handled, and logs who and
// why. Never a money event: those leave only through Resolve, once their
// outcome is applied (checked against the ledger), so no hand removal can
// lose a payment.
func Discard(ctx context.Context, store HeldStore, heldID, reason string) (Held, error) {
	if strings.TrimSpace(reason) == "" {
		return Held{}, errors.New("discard needs a reason")
	}
	m, err := find(ctx, store, heldID)
	if err != nil {
		return Held{}, err
	}
	event := HeldType(m.Data)
	if IsMoney(event) {
		_ = store.Release(ctx, []string{m.AckID})
		return m, fmt.Errorf("held message %s is a money event (%s): it leaves only through jobs resolve once applied", m.ID, event)
	}
	if err := store.Ack(ctx, m.AckID); err != nil {
		_ = store.Release(ctx, []string{m.AckID})
		return m, fmt.Errorf("discard %s: %w", m.ID, err)
	}
	slog.WarnContext(ctx, "held message discarded by hand", "held_id", m.ID, "held_from", m.Attributes["held_from"], "type", event,
		"route", m.Attributes["refused_route"], "refused_reason", m.Attributes["refused_reason"], "reason", reason)
	return m, nil
}

// ResolveApplied walks the whole hold and removes every money event whose
// outcome applied says is in place (the hold sweep): commerce decided it again
// and common applied it, so the held copy is spent. Nothing is ever published.
// Every other message, money not yet applied included, is handed back
// untouched at the end. It returns how many it removed and how many it left.
func ResolveApplied(ctx context.Context, store HeldStore, applied Applied) (resolved, left int, err error) {
	var leased []string
	defer func() {
		if len(leased) == 0 {
			return
		}
		if rerr := store.Release(context.WithoutCancel(ctx), leased); rerr != nil {
			slog.WarnContext(ctx, "held messages not released; they return when their lease ends", "count", len(leased), "error", rerr)
		}
	}()
	for round := 0; round < pullRounds; round++ {
		batch, perr := store.Pull(ctx)
		if perr != nil {
			return resolved, left, fmt.Errorf("pull the hold: %w", perr)
		}
		if len(batch) == 0 {
			break
		}
		for _, m := range batch {
			event := HeldType(m.Data)
			if !IsMoney(event) {
				leased, left = append(leased, m.AckID), left+1
				continue
			}
			ok, aerr := applied(ctx, m)
			if aerr != nil || !ok {
				if aerr != nil {
					slog.WarnContext(ctx, "held money event not checked; left on the hold", "held_id", m.ID, "type", event, "error", aerr)
				}
				leased, left = append(leased, m.AckID), left+1
				continue
			}
			if aerr := store.Ack(ctx, m.AckID); aerr != nil {
				slog.WarnContext(ctx, "held money event applied but not removed; the next sweep tries again", "held_id", m.ID, "error", aerr)
				leased, left = append(leased, m.AckID), left+1
				continue
			}
			resolved++
			slog.InfoContext(ctx, "held money event resolved", "held_id", m.ID, "type", event,
				"refused_route", m.Attributes["refused_route"])
		}
	}
	return resolved, left, nil
}

func replayOne(ctx context.Context, store HeldStore, publish Republish, vouch Vouch, blobs Blobs, m Held) error {
	event := HeldType(m.Data)
	if IsMoney(event) {
		_ = store.Release(ctx, []string{m.AckID})
		return fmt.Errorf("held message %s (%s): %w", m.ID, event, ErrMoneyHeld)
	}
	suffix := TopicSuffix(event)
	switch suffix {
	case "":
		_ = store.Release(ctx, []string{m.AckID})
		return fmt.Errorf("held message %s has type %q, which no topic carries; left on the hold", m.ID, event)
	case "results":
	case "requests":
		ok, err := vouch(ctx, m)
		if err != nil {
			_ = store.Release(ctx, []string{m.AckID})
			return fmt.Errorf("check held message %s: %w; left on the hold", m.ID, err)
		}
		if !ok {
			_ = store.Release(ctx, []string{m.AckID})
			return fmt.Errorf("held message %s (%s): %w; left on the hold", m.ID, event, ErrUnvouched)
		}
	default:
		_ = store.Release(ctx, []string{m.AckID})
		return fmt.Errorf("held message %s (%s on %s): %w; left on the hold for a person", m.ID, event, suffix, ErrUnvouched)
	}
	// What is sent is the original envelope (a try-on dead-letter record unwrapped), and only once
	// its data can still be read: a held copy is restored to the claim-check key it came from, under
	// compute/, which its receivers read.
	data, err := replayable(ctx, blobs, m.Data)
	if err != nil {
		_ = store.Release(ctx, []string{m.AckID})
		return fmt.Errorf("held message %s (%s): %w; left on the hold", m.ID, event, err)
	}
	attrs := make(map[string]string, len(m.Attributes))
	for k, v := range m.Attributes {
		if !strings.HasPrefix(k, "refused_") && k != HeldDataAttr && k != "held_from" {
			attrs[k] = v
		}
	}
	// The subscriptions route on `type`: take it from the envelope that was checked, never from the
	// held attributes, which whoever published the held copy chose.
	attrs["type"] = event
	attrs["replayed_from"] = m.ID
	if err := publish(ctx, suffix, data, attrs); err != nil {
		_ = store.Release(ctx, []string{m.AckID})
		return fmt.Errorf("publish held message %s: %w; left on the hold", m.ID, err)
	}
	slog.InfoContext(ctx, "dead message replayed", "held_id", m.ID, "type", event, "topic", suffix,
		"refused_route", m.Attributes["refused_route"])
	if err := store.Ack(ctx, m.AckID); err != nil {
		// Published, so a second replay is harmless (applied once); say so.
		return fmt.Errorf("held message %s replayed but still on the hold (%w): replaying it again is safe", m.ID, err)
	}
	return nil
}

// replayable returns the envelope to send again for held bytes raw: the
// original (unwrapped from a try-on dead-letter record), its data checked
// readable, a held copy restored to its claim-check key under compute/.
func replayable(ctx context.Context, blobs Blobs, raw []byte) ([]byte, error) {
	h := readHeld(raw)
	if !h.readable {
		return nil, errors.New("unreadable envelope")
	}
	if h.Data != nil {
		return h.envelope("")
	}
	if h.DataRef == nil {
		return nil, errors.New("the envelope carries neither data nor a claim check")
	}
	if blobs == nil {
		return nil, errors.New("no storage to check its claim check")
	}
	key := h.DataRef.Key
	if src := computeKey(blobs.Prefix(), key); src != "" {
		if src != ownClaimCheck(blobs.Prefix(), h) {
			return nil, errors.New("its held data is not its own claim check's copy; left for a person")
		}
		if err := blobs.Copy(ctx, key, src); err != nil {
			if errors.Is(err, storage.ErrMissing) {
				return nil, ErrDataGone
			}
			return nil, fmt.Errorf("restore its claim check: %w", err)
		}
		return h.envelope(src)
	}
	if _, err := blobs.Get(ctx, key); err != nil {
		if errors.Is(err, storage.ErrMissing) {
			return nil, ErrDataGone
		}
		return nil, fmt.Errorf("read its claim check: %w", err)
	}
	return h.envelope("")
}

// PubSubHold is the hold on Pub/Sub: synchronous pull, ack and release
// through the subscription admin API.
type PubSubHold struct {
	client       *pubsub.Client
	subscription string
	prefix       string
	project      string
}

// NewPubSubHold reads <prefix>-dead-letter-hold in project.
func NewPubSubHold(ctx context.Context, project, prefix string) (*PubSubHold, error) {
	client, err := pubsub.NewClient(ctx, project)
	if err != nil {
		return nil, fmt.Errorf("pubsub client: %w", err)
	}
	return &PubSubHold{client: client, project: project, prefix: prefix,
		subscription: fmt.Sprintf("projects/%s/subscriptions/%s-%s", project, prefix, HoldSubscription)}, nil
}

func (h *PubSubHold) Pull(ctx context.Context) ([]Held, error) {
	res, err := h.client.SubscriptionAdminClient.Pull(ctx, &pubsubpb.PullRequest{Subscription: h.subscription, MaxMessages: 100})
	if err != nil {
		return nil, err
	}
	out := make([]Held, 0, len(res.ReceivedMessages))
	for _, r := range res.ReceivedMessages {
		m := r.GetMessage()
		out = append(out, Held{AckID: r.GetAckId(), ID: m.GetMessageId(), Data: m.GetData(), Attributes: m.GetAttributes(),
			Published: m.GetPublishTime().AsTime()})
	}
	return out, nil
}

func (h *PubSubHold) Ack(ctx context.Context, ackID string) error {
	return h.client.SubscriptionAdminClient.Acknowledge(ctx, &pubsubpb.AcknowledgeRequest{Subscription: h.subscription, AckIds: []string{ackID}})
}

// releaseChunk keeps each ModifyAckDeadline request well under Pub/Sub's
// request size limit (ack IDs run to about 200 bytes).
const releaseChunk = 1000

func (h *PubSubHold) Release(ctx context.Context, ackIDs []string) error {
	var errs []error
	for start := 0; start < len(ackIDs); start += releaseChunk {
		end := min(start+releaseChunk, len(ackIDs))
		if err := h.client.SubscriptionAdminClient.ModifyAckDeadline(ctx, &pubsubpb.ModifyAckDeadlineRequest{
			Subscription: h.subscription, AckIds: ackIDs[start:end], AckDeadlineSeconds: 0}); err != nil {
			errs = append(errs, err)
		}
	}
	return errors.Join(errs...)
}

// Rehold publishes to the dead-letter topic, the hold (bus.Rehold), and returns the new held copy's ID.
func (h *PubSubHold) Rehold(ctx context.Context, data []byte, attrs map[string]string) (string, error) {
	p := h.client.Publisher(h.prefix + "-dead-letter")
	defer p.Stop()
	return p.Publish(ctx, &pubsub.Message{Data: data, Attributes: attrs}).Get(ctx)
}

// Publish republishes to <prefix>-<suffix> (Republish).
func (h *PubSubHold) Publish(ctx context.Context, suffix string, data []byte, attrs map[string]string) error {
	p := h.client.Publisher(h.prefix + "-" + suffix)
	defer p.Stop()
	_, err := p.Publish(ctx, &pubsub.Message{Data: data, Attributes: attrs}).Get(ctx)
	return err
}

func (h *PubSubHold) Close() error { return h.client.Close() }
