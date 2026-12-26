// Package kafka is the transport: event names and lanes, the envelope with
// its claim-check (every payload goes by data_ref, §5.3), a producer for the
// outbox, and consumers that commit after their handler succeeds, or after
// a few failed attempts once the failure is recorded (at-least-once, §9.2;
// shared-messaging.md rule 10).
package kafka

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"encoding/json"
	"errors"
	"fmt"
	"log/slog"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/google/uuid"
	kgo "github.com/segmentio/kafka-go"
	"github.com/segmentio/kafka-go/sasl/scram"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/metrics"
)

// Events (system-design.md §5.3): the envelope's type, and the schema its
// data must match (api/common/contract/<event>.schema.json).
const (
	EventCaptureUploaded       = "apparule.capture.uploaded"
	EventMediaUploaded         = "apparule.media.uploaded"
	EventModerationDecided     = "apparule.moderation.decided"
	EventCaptureReady          = "apparule.capture.ready"
	EventOrdersTransition      = "apparule.orders.transition"
	EventPaymentsProviderEvent = "apparule.payments.provider_event"
	EventPayoutsRecipient      = "apparule.payouts.recipient_requested"
	EventLedgerReconcile       = "apparule.ledger.reconcile_requested"
	EventNotificationsCreated  = "apparule.notifications.created"
	EventCaptureMeasured       = "apparule.capture.measured"
	EventPaymentsOutcome       = "apparule.payments.outcome"

	// The social set (docs/social-contract.md): transcoding, live channels, ads.
	EventMediaTranscodeRequested = "apparule.media.transcode_requested"
	EventMediaTranscodeResult    = "apparule.media.transcode_result"
	EventLiveRequested           = "apparule.live.requested"
	EventLiveState               = "apparule.live.state"
	EventAdsSpendBatch           = "apparule.ads.spend_batch"
	EventAdsCampaignState        = "apparule.ads.campaign_state"
	EventAdsRefundRequested      = "apparule.ads.refund_requested"

	// Post to 3D and Try On: a 3D garment made from a post or a sketch.
	EventTryOnGarmentRequested = "apparule.tryon.garment_requested"
	EventTryOnGarmentResult    = "apparule.tryon.garment_result"

	// Try On pictures (R59): one photo-realistic render of a shopper in a look.
	EventTryOnRenderRequested = "apparule.tryon.render_requested"
	EventTryOnRenderResult    = "apparule.tryon.render_result"

	EventBodyMeshRequested = "apparule.body.mesh_requested"
	EventBodyMeshResult    = "apparule.body.mesh_result"
	// Post categories (R120): common reads a published post's pictures into tags itself.
	EventSocialPostTagRequested = "apparule.social.post_tag_requested"
)

// Topics are the lanes of the CueLABS shared message bus, which every
// product reads and writes (decisions.md X-11; the CueLABS delivery
// standard's shared-messaging.md). The event type says whose message it is.
const (
	TopicUploads  = "cuelabs.uploads"  // upload gateways -> control planes
	TopicRequests = "cuelabs.requests" // control planes -> processing
	TopicResults  = "cuelabs.results"  // processing -> control planes
)

// Product prefixes every event type this service may handle.
const Product = "apparule."

// TopicFor names the lane an event travels on.
var TopicFor = map[string]string{
	EventCaptureUploaded:       TopicUploads,
	EventMediaUploaded:         TopicUploads,
	EventModerationDecided:     TopicUploads,
	EventCaptureReady:          TopicRequests,
	EventOrdersTransition:      TopicRequests,
	EventPaymentsProviderEvent: TopicRequests,
	EventPayoutsRecipient:      TopicRequests,
	EventLedgerReconcile:       TopicRequests,
	EventNotificationsCreated:  TopicRequests,
	EventCaptureMeasured:       TopicResults,
	EventPaymentsOutcome:       TopicResults,

	EventMediaTranscodeRequested: TopicRequests,
	EventMediaTranscodeResult:    TopicResults,
	EventLiveRequested:           TopicRequests,
	EventLiveState:               TopicResults,
	EventAdsSpendBatch:           TopicRequests,
	EventAdsCampaignState:        TopicResults,
	EventAdsRefundRequested:      TopicRequests,

	EventTryOnGarmentRequested: TopicRequests,
	EventTryOnGarmentResult:    TopicResults,

	EventTryOnRenderRequested: TopicRequests,
	EventTryOnRenderResult:    TopicResults,

	EventBodyMeshRequested:      TopicRequests,
	EventBodyMeshResult:         TopicResults,
	EventSocialPostTagRequested: TopicRequests,
}

// EnvelopeVersion is what every producer sends (the schema_version attribute of a Pub/Sub message).
const EnvelopeVersion = envelopeVersion

// Producers send envelopeVersion; consumers accept supportedMajor only.
const (
	envelopeVersion = "1.0"
	supportedMajor  = "1"
)

type Envelope struct {
	Type       string          `json:"type"`
	Version    string          `json:"version"`
	ID         string          `json:"id"`
	ProducedAt string          `json:"produced_at"`
	RequestID  string          `json:"request_id,omitempty"`
	Data       json.RawMessage `json:"data,omitempty"`
	DataRef    *ObjectRef      `json:"data_ref,omitempty"`
}

type ObjectRef struct {
	Bucket      string `json:"bucket"`
	Key         string `json:"key"`
	Size        int64  `json:"size,omitempty"`
	ContentType string `json:"content_type,omitempty"`
	SHA256      string `json:"sha256,omitempty"`
}

// Blobs is the slice of object storage the claim-check needs.
type Blobs interface {
	Bucket() string
	Prefix() string
	Put(ctx context.Context, key string, data []byte, contentType string) error
	Get(ctx context.Context, key string) ([]byte, error)
}

func dialer(cfg config.Kafka) (*kgo.Dialer, *kgo.Transport, error) {
	d := &kgo.Dialer{Timeout: 10 * time.Second, DualStack: true}
	t := &kgo.Transport{}
	if cfg.Username == "" {
		return d, t, nil
	}
	// SASL/SCRAM over TLS, the product's own Kafka user (X-11).
	mechanism, err := scram.Mechanism(scram.SHA256, cfg.Username, cfg.Password)
	if err != nil {
		return nil, nil, err
	}
	tlsCfg := &tls.Config{MinVersion: tls.VersionTLS12}
	if cfg.SSLCA != "" {
		pool := x509.NewCertPool()
		if !pool.AppendCertsFromPEM([]byte(cfg.SSLCA)) {
			return nil, nil, errors.New("KAFKA_SSL_CA is not a PEM certificate")
		}
		tlsCfg.RootCAs = pool
	}
	d.SASLMechanism, d.TLS = mechanism, tlsCfg
	t.SASL, t.TLS = mechanism, tlsCfg
	return d, t, nil
}

// Message is a built, validated envelope addressed to a lane, whichever bus
// sends it. Value is the envelope's JSON; Key keeps the messages of one subject
// in order (the Kafka partition key, the Pub/Sub ordering key).
type Message struct {
	Event     string
	Topic     string // the lane: TopicUploads, TopicRequests or TopicResults
	Key       string
	RequestID string
	Value     []byte
}

// Sender is what the outbox publisher and the live provider need of a bus
// driver: build a message, then send a batch and return once the bus has
// accepted every one (mark-after-ack).
type Sender interface {
	Message(ctx context.Context, event, key, requestID string, data json.RawMessage) (Message, error)
	Write(ctx context.Context, msgs ...Message) error
}

// WriteErrors is the outcome of a Write that failed: one entry per message, in
// the order sent, nil for a message the bus accepted.
type WriteErrors []error

func (w WriteErrors) Error() string {
	var first error
	n := 0
	for _, err := range w {
		if err != nil {
			n++
			if first == nil {
				first = err
			}
		}
	}
	return fmt.Sprintf("%d of %d messages failed: %v", n, len(w), first)
}

// Unwrap lets errors.Is and errors.As see each message's error.
func (w WriteErrors) Unwrap() []error { return w }

// permanentError marks a bus refusal that sending the message again will not change.
type permanentError struct{ error }

func (p permanentError) Unwrap() error { return p.error }

// MarkPermanent says the bus refused a message for a reason that will not change
// (too large, malformed); any other failure is the bus or the network being
// away, and the row waits in the outbox.
func MarkPermanent(err error) error {
	if err == nil {
		return nil
	}
	return permanentError{err}
}

// IsPermanent reports whether err was marked by MarkPermanent.
func IsPermanent(err error) bool {
	var p permanentError
	return errors.As(err, &p)
}

// Builder turns an event into a Message: it validates the data against its
// schema, writes the claim-check object and addresses the envelope to its
// lane. Every driver's producer embeds it, so the bytes on the bus are the same.
type Builder struct {
	contract *Contract
	blobs    Blobs
}

func NewBuilder(contract *Contract, blobs Blobs) *Builder {
	return &Builder{contract: contract, blobs: blobs}
}

// Producer publishes envelopes to Kafka; only the outbox publisher and the live
// provider use it.
type Producer struct {
	*Builder
	writer *kgo.Writer
}

func NewProducer(cfg config.Kafka, contract *Contract, blobs Blobs) (*Producer, error) {
	_, transport, err := dialer(cfg)
	if err != nil {
		return nil, err
	}
	return &Producer{
		Builder: NewBuilder(contract, blobs),
		writer: &kgo.Writer{
			Addr:         kgo.TCP(cfg.Brokers...),
			Balancer:     &kgo.Hash{},
			RequiredAcks: kgo.RequireAll,
			Transport:    transport,
			BatchTimeout: 20 * time.Millisecond,
		},
	}, nil
}

func (p *Producer) Close() error { return p.writer.Close() }

// Warm opens the producer's broker connections with a metadata read on the writer's own transport.
func (p *Producer) Warm(ctx context.Context) error {
	c := &kgo.Client{Addr: p.writer.Addr, Transport: p.writer.Transport, Timeout: 10 * time.Second}
	_, err := c.Metadata(ctx, &kgo.MetadataRequest{})
	return err
}

// Message builds a validated envelope for an event, addressed to its lane.
// The data goes to compute/ in storage and the message carries the pointer:
// every product can read the lanes (shared-messaging.md rule 3). requestID
// is the piece of work the message belongs to, kept on re-send.
func (p *Builder) Message(ctx context.Context, event, key, requestID string, data json.RawMessage) (Message, error) {
	topic, ok := TopicFor[event]
	if !ok {
		return Message{}, fmt.Errorf("%w: no topic for event %s", ErrContract, event)
	}
	if err := p.contract.Validate(event, data); err != nil {
		return Message{}, fmt.Errorf("%w: %s: %v", ErrContract, event, err)
	}
	env := Envelope{Type: event, Version: envelopeVersion, ID: uuid.NewString(), ProducedAt: time.Now().UTC().Format(time.RFC3339Nano),
		RequestID: requestID}
	objKey := fmt.Sprintf("%s/%s.json", payloadPrefix(p.blobs.Prefix(), event), env.ID)
	if err := p.blobs.Put(ctx, objKey, data, "application/json"); err != nil {
		return Message{}, err
	}
	env.DataRef = &ObjectRef{Bucket: p.blobs.Bucket(), Key: objKey, Size: int64(len(data)), ContentType: "application/json"}
	raw, err := json.Marshal(env)
	if err != nil {
		return Message{}, err
	}
	if err := p.contract.Validate("envelope", raw); err != nil {
		return Message{}, fmt.Errorf("%w: envelope: %v", ErrContract, err)
	}
	return Message{Event: event, Topic: topic, Key: key, RequestID: requestID, Value: raw}, nil
}

// payloadPrefix is where an event's payload object waits: the live lane has its own folder, so the live
// provider's account never needs the other jobs' payloads.
func payloadPrefix(root, event string) string {
	if strings.HasPrefix(event, "apparule.live.") {
		return root + "/compute/live"
	}
	return root + "/compute"
}

// Write sends the batch and returns once the brokers acknowledged all of it.
// A failure is a WriteErrors naming each message's outcome, with the refusals
// that sending again cannot cure marked permanent.
func (p *Producer) Write(ctx context.Context, msgs ...Message) error {
	out := make([]kgo.Message, len(msgs))
	for i, m := range msgs {
		out[i] = kgo.Message{Topic: m.Topic, Key: []byte(m.Key), Value: m.Value}
	}
	return fromKafkaErrors(p.writer.WriteMessages(ctx, out...))
}

// fromKafkaErrors turns the writer's per-message errors into WriteErrors.
func fromKafkaErrors(err error) error {
	var werrs kgo.WriteErrors
	if !errors.As(err, &werrs) {
		return err
	}
	out := make(WriteErrors, len(werrs))
	for i, werr := range werrs {
		out[i] = werr
		var ke kgo.Error
		if errors.As(werr, &ke) {
			switch ke {
			case kgo.MessageSizeTooLarge, kgo.InvalidMessage, kgo.InvalidMessageSize, kgo.InvalidRecord:
				out[i] = MarkPermanent(werr)
			}
		}
	}
	return out
}

// Handler processes one validated payload. An error is retried a few times
// with backoff; ctx carries the message's request_id (RequestID).
type Handler func(ctx context.Context, data json.RawMessage) error

// Failure records, where the handler's domain allows, a message whose
// handler kept failing; the message is then committed (rule 10).
type Failure func(ctx context.Context, data json.RawMessage, cause error) error

// DeadMessage identifies a message the consumer gave up on. Envelope is the
// raw message, which carries ids and a pointer to the payload, never the
// payload; the store keeps it only when it is small valid JSON.
type DeadMessage struct {
	Topic, Event, RequestID string
	Envelope                []byte
	Cause                   error
	Attempts                int
}

// DeadLetter stores a DeadMessage durably; an error means it is not stored
// yet, and one wrapping ErrUnstorable means this message can never be stored.
type DeadLetter func(ctx context.Context, m DeadMessage) error

// ErrUnstorable marks a DeadLetter failure that retrying cannot cure, such as
// a value the database refuses.
var ErrUnstorable = errors.New("message cannot be stored")

// SetBackoff sets the wait before a handler's second attempt (doubling for the
// third); tests use it to keep the three attempts short.
func (c *Consumer) SetBackoff(d time.Duration) { c.backoff = d }

// SetDeadLetter sets where a message that can never be handled is kept.
func (c *Consumer) SetDeadLetter(d DeadLetter) { c.dead = d }

type requestIDKey struct{}

// RequestID is the request_id of the message being handled, or "".
func RequestID(ctx context.Context) string {
	id, _ := ctx.Value(requestIDKey{}).(string)
	return id
}

// WithRequestID hands a handler the request_id of its message.
func WithRequestID(ctx context.Context, id string) context.Context {
	return context.WithValue(ctx, requestIDKey{}, id)
}

const (
	handlerAttempts = 3
	retryBackoff    = time.Second
)

// source is the slice of a kafka-go reader a consumer uses.
type source interface {
	FetchMessage(ctx context.Context) (kgo.Message, error)
	CommitMessages(ctx context.Context, msgs ...kgo.Message) error
	Close() error
}

// Consumer reads one topic and routes each message to the handler for its
// event type. It never stops on a bad message: the lanes are shared. Where
// CPU is always allocated, Run consumes in a loop; on request-based CPU
// (S-14) Drain consumes inside the request that asks.
type Consumer struct {
	reader   source
	client   *kgo.Client
	group    string
	topic    string
	handlers map[string]Handler
	failures map[string]Failure
	contract *Contract
	blobs    Blobs
	attempts int
	backoff  time.Duration
	// keepAttempts and keepBudget cap how long keep retries a store that is
	// away; zero uses keepAttemptsMax and keepBudgetMax.
	keepAttempts int
	keepBudget   time.Duration
	// dead receives a message that can never be handled, so it is kept
	// instead of dropped; nil only where nothing stores it.
	dead    DeadLetter
	running atomic.Bool
	// drainSlot keeps two settles from fetching on one reader at once; a settle waits for it no longer than its budget.
	drainSlot     chan struct{}
	drainSlotOnce sync.Once
	// idle overrides drainIdle (tests).
	idle time.Duration
	// caughtUp answers whether the group has committed everything on the topic.
	caughtUp func(ctx context.Context) (bool, error)
	// lastLag is the lag the latest check read; lagKnown is false until one has.
	lastLag  atomic.Int64
	lagKnown atomic.Bool
}

func NewConsumer(cfg config.Kafka, group, topic string, handlers map[string]Handler, failures map[string]Failure, contract *Contract, blobs Blobs) (*Consumer, error) {
	d, t, err := dialer(cfg)
	if err != nil {
		return nil, err
	}
	c := &Consumer{
		client: &kgo.Client{Addr: kgo.TCP(cfg.Brokers...), Transport: t, Timeout: 10 * time.Second},
		group:  group,
		reader: kgo.NewReader(kgo.ReaderConfig{
			Brokers:     cfg.Brokers,
			GroupID:     group,
			Topic:       topic,
			Dialer:      d,
			StartOffset: kgo.FirstOffset,
			MaxWait:     time.Second,
		}),
		topic: topic, handlers: handlers, failures: failures, contract: contract, blobs: blobs,
		attempts: handlerAttempts, backoff: retryBackoff,
	}
	c.caughtUp = c.CaughtUp
	return c, nil
}

// NewRouter is a Consumer with no broker client: it only handles the messages
// handed to Process, which is all the Pub/Sub push front end needs.
func NewRouter(topic string, handlers map[string]Handler, failures map[string]Failure, contract *Contract, blobs Blobs) *Consumer {
	return &Consumer{topic: topic, handlers: handlers, failures: failures, contract: contract, blobs: blobs,
		attempts: handlerAttempts, backoff: retryBackoff}
}

// Topic is the topic the consumer reads.
func (c *Consumer) Topic() string { return c.topic }

// Warm opens the consumer's broker and group-coordinator connections by reading the lag once.
func (c *Consumer) Warm(ctx context.Context) error {
	_, err := c.Lag(ctx)
	return err
}

func (c *Consumer) Running() bool { return c.running.Load() }

// Run blocks until ctx ends; nothing else stops it.
func (c *Consumer) Run(ctx context.Context) error {
	c.running.Store(true)
	defer func() { c.running.Store(false); _ = c.reader.Close() }()
	failed := 0
	for {
		msg, err := c.reader.FetchMessage(ctx)
		if err != nil {
			if ctx.Err() != nil {
				return nil
			}
			slog.Warn("fetch failed; retrying", "topic", c.topic, "error", err)
			if !sleep(ctx, fetchBackoff(c.backoff, failed)) {
				return nil
			}
			failed++
			continue
		}
		failed = 0
		if !c.process(ctx, msg.Offset, msg.Value) {
			return nil // ctx ended mid-work: leave the offset for redelivery
		}
		if err := c.reader.CommitMessages(ctx, msg); err != nil && ctx.Err() == nil {
			slog.Warn("commit failed; the message may be redelivered", "topic", c.topic, "offset", msg.Offset, "error", err)
		}
	}
}

// drainIdle is how long Drain waits for a message before it checks the lag.
const drainIdle = 2 * time.Second

// Drain handles messages inside the caller's request until the group has
// committed everything on the topic, budget passes or ctx ends, and reports
// whether it caught up. While Run consumes (CPU always allocated) it only
// waits for Run to catch up.
func (c *Consumer) Drain(ctx context.Context, budget time.Duration) (bool, error) {
	defer c.reportLag()
	if c.Running() {
		if err := c.WaitCaughtUp(ctx, budget); err != nil {
			return false, err
		}
		return true, nil
	}
	bctx, cancel := context.WithTimeout(ctx, budget)
	defer cancel()
	c.drainSlotOnce.Do(func() { c.drainSlot = make(chan struct{}, 1) })
	select {
	case c.drainSlot <- struct{}{}:
		defer func() { <-c.drainSlot }()
	case <-bctx.Done():
		return false, nil // another settle held the reader for the whole budget
	}
	idle := c.idle
	if idle == 0 {
		idle = drainIdle
	}
	var lastErr error
	failed := 0
	for {
		ok, err := c.caughtUp(bctx)
		if err == nil && ok {
			return true, nil
		}
		if err != nil {
			lastErr = err
		}
		fctx, stop := context.WithTimeout(bctx, idle)
		msg, err := c.reader.FetchMessage(fctx)
		stop()
		switch {
		case err == nil:
			failed = 0
			if !c.process(ctx, msg.Offset, msg.Value) {
				return false, nil // ctx ended mid-work: leave the offset for redelivery
			}
			if err := c.reader.CommitMessages(ctx, msg); err != nil && ctx.Err() == nil {
				slog.Warn("commit failed; the message may be redelivered", "topic", c.topic, "offset", msg.Offset, "error", err)
			}
		case bctx.Err() != nil:
			return false, lastErr
		case errors.Is(err, context.DeadlineExceeded):
			// Nothing arrived in time: look at the lag again.
		default:
			lastErr = err
			slog.Warn("fetch failed; retrying", "topic", c.topic, "error", err)
			if !sleep(bctx, fetchBackoff(c.backoff, failed)) {
				return false, lastErr
			}
			failed++
		}
	}
}

// CaughtUp reports whether the group has committed every message now on
// the topic, across all partitions and whichever instance holds them.
func (c *Consumer) CaughtUp(ctx context.Context) (bool, error) {
	lag, err := c.Lag(ctx)
	return err == nil && lag == 0, err
}

// Lag is how many messages on the topic the group has not committed, summed
// across all partitions. The last value read is what Drain reports as the
// consumer-lag metric.
func (c *Consumer) Lag(ctx context.Context) (int64, error) {
	meta, err := c.client.Metadata(ctx, &kgo.MetadataRequest{Topics: []string{c.topic}})
	if err != nil {
		return 0, err
	}
	if len(meta.Topics) != 1 || meta.Topics[0].Error != nil {
		return 0, fmt.Errorf("metadata for %s: %v", c.topic, meta.Topics)
	}
	ids := make([]int, 0, len(meta.Topics[0].Partitions))
	reqs := make([]kgo.OffsetRequest, 0, 2*len(meta.Topics[0].Partitions))
	for _, p := range meta.Topics[0].Partitions {
		ids = append(ids, p.ID)
		reqs = append(reqs, kgo.FirstOffsetOf(p.ID), kgo.LastOffsetOf(p.ID))
	}
	offsets, err := c.client.ListOffsets(ctx, &kgo.ListOffsetsRequest{Topics: map[string][]kgo.OffsetRequest{c.topic: reqs}})
	if err != nil {
		return 0, err
	}
	committed, err := c.client.OffsetFetch(ctx, &kgo.OffsetFetchRequest{GroupID: c.group, Topics: map[string][]int{c.topic: ids}})
	if err != nil {
		return 0, err
	}
	if committed.Error != nil {
		return 0, committed.Error
	}
	at := map[int]int64{}
	for _, p := range committed.Topics[c.topic] {
		if p.Error != nil {
			return 0, p.Error
		}
		at[p.Partition] = p.CommittedOffset
	}
	var lag int64
	for _, p := range offsets.Topics[c.topic] {
		if p.Error != nil {
			return 0, p.Error
		}
		next, ok := at[p.Partition]
		if !ok || next < 0 {
			next = p.FirstOffset // never committed: the group starts at the first offset
		}
		if next < p.LastOffset {
			lag += p.LastOffset - next
		}
	}
	c.lastLag.Store(lag)
	c.lagKnown.Store(true)
	return lag, nil
}

// reportLag emits the last lag a check read, once per drain, as the lane's
// consumer-lag gauge; nothing is emitted before a check has read one.
func (c *Consumer) reportLag() {
	if !c.lagKnown.Load() {
		return
	}
	metrics.Gauge(metrics.ConsumerLag, float64(c.lastLag.Load()), "lane:"+c.topic, "group:"+c.group)
}

// WaitCaughtUp polls CaughtUp until it holds or max passes.
func (c *Consumer) WaitCaughtUp(ctx context.Context, max time.Duration) error {
	ctx, cancel := context.WithTimeout(ctx, max)
	defer cancel()
	for {
		ok, err := c.caughtUp(ctx)
		if ok {
			return nil
		}
		if !sleep(ctx, 250*time.Millisecond) {
			if err != nil {
				return err
			}
			return fmt.Errorf("%s: group %s still behind after %s", c.topic, c.group, max)
		}
	}
}

// process handles one message read from Kafka; see Process.
func (c *Consumer) process(ctx context.Context, offset int64, raw []byte) bool {
	return c.Process(ctx, raw, "offset", offset)
}

// Process handles one message and reports whether it may be committed (Kafka)
// or acknowledged (Pub/Sub push): false only when ctx ended before the work
// finished, so the bus redelivers it. The Kafka loop and the push handler are
// two front ends over it, so a message is opened, retried, recorded and
// dead-lettered the same way on both buses. attrs are extra log attributes
// naming where the message came from (offset, message id).
func (c *Consumer) Process(ctx context.Context, raw []byte, attrs ...any) bool {
	env, err := c.unwrap(raw)
	if errors.Is(err, errNotOurs) {
		return true // another product's event, or one this service doesn't handle
	}
	if err != nil {
		// Can never succeed; never log the payload (never-log list).
		slog.Error("dead-lettering invalid message", with(attrs, "topic", c.topic, "error", err)...)
		return c.keep(ctx, DeadMessage{Topic: c.topic, Event: typeOf(raw), Envelope: raw, Cause: err, Attempts: 1})
	}
	ctx = WithRequestID(ctx, env.RequestID)
	var data json.RawMessage
	for attempt := 1; ; attempt++ {
		data, err = c.load(ctx, env)
		if errors.Is(err, ErrContract) {
			slog.Error("dead-lettering invalid message", with(attrs, "topic", c.topic, "event", env.Type, "request_id", env.RequestID, "error", err)...)
			return c.keep(ctx, DeadMessage{Topic: c.topic, Event: env.Type, RequestID: env.RequestID, Envelope: raw, Cause: err, Attempts: attempt})
		}
		if err == nil {
			if err = c.handlers[env.Type](ctx, data); err == nil {
				return true
			}
		}
		if ctx.Err() != nil {
			return false
		}
		if attempt >= c.attempts {
			break
		}
		slog.Warn("handler failed; retrying", with(attrs, "topic", c.topic, "event", env.Type, "request_id", env.RequestID,
			"attempt", attempt, "error", err)...)
		if !sleep(ctx, c.backoff<<(attempt-1)) {
			return false
		}
	}
	slog.Error("handler kept failing; dead-lettered and skipped", with(attrs, "topic", c.topic, "event", env.Type,
		"request_id", env.RequestID, "attempts", c.attempts, "error", err)...)
	if fail := c.failures[env.Type]; fail != nil && data != nil {
		if ferr := fail(ctx, data, err); ferr != nil {
			slog.Error("recording the failure failed", with(attrs, "event", env.Type, "request_id", env.RequestID, "error", ferr)...)
		}
	}
	return c.keep(ctx, DeadMessage{Topic: c.topic, Event: env.Type, RequestID: env.RequestID, Envelope: raw, Cause: err, Attempts: c.attempts})
}

// with puts a message's origin attributes (offset, message id) after the log's own.
func with(origin []any, own ...any) []any { return append(own, origin...) }

const (
	keepAttemptsMax = 10
	keepBudgetMax   = 2 * time.Minute
)

// keep stores a dead message and reports whether its offset may be committed.
// A store that is away is retried, by count and by time, because committing
// first would lose the message. One that refuses the message for good is tried
// once more with the envelope left out; if that is refused too, or the retries
// run out, the message is logged by identifiers only and committed, so one
// poison message never stalls the lane.
func (c *Consumer) keep(ctx context.Context, m DeadMessage) bool {
	if c.dead == nil {
		return ctx.Err() == nil
	}
	attempts, budget := c.keepAttempts, c.keepBudget
	if attempts == 0 {
		attempts = keepAttemptsMax
	}
	if budget == 0 {
		budget = keepBudgetMax
	}
	started := time.Now()
	for attempt := 1; ; attempt++ {
		err := c.dead(ctx, m)
		if err == nil {
			return true
		}
		if ctx.Err() != nil {
			return false
		}
		if errors.Is(err, ErrUnstorable) && m.Envelope != nil {
			m.Envelope = nil
			continue
		}
		if errors.Is(err, ErrUnstorable) || attempt >= attempts || time.Since(started) > budget {
			slog.Error("dead message not stored; committed without it", "topic", m.Topic, "event", m.Event, "request_id", m.RequestID,
				"attempts", attempt, "unstorable", errors.Is(err, ErrUnstorable))
			return true
		}
		slog.Error("keeping the dead message failed; retrying", "topic", m.Topic, "event", m.Event, "request_id", m.RequestID, "error", err)
		if !sleep(ctx, min(time.Duration(attempt)*c.backoff, 30*time.Second)) {
			return false
		}
	}
}

// typeOf is the envelope type of a raw message, "" when unreadable.
func typeOf(raw []byte) string {
	var head struct {
		Type string `json:"type"`
	}
	_ = json.Unmarshal(raw, &head)
	return head.Type
}

// fetchMaxBackoff caps the wait between failed fetches.
const fetchMaxBackoff = 8 * time.Second

// fetchBackoff is the wait after the failed-th failed fetch in a row: base, then doubling to fetchMaxBackoff, so a
// broker that cannot be dialled is not redialled every second from every lane (each unanswered dial holds one of the
// instance's few NAT ports for 30 s, and a retry storm keeps them all taken).
func fetchBackoff(base time.Duration, failed int) time.Duration {
	if failed < 0 {
		failed = 0
	}
	if failed > 8 {
		failed = 8
	}
	return min(base<<failed, max(fetchMaxBackoff, base))
}

func sleep(ctx context.Context, d time.Duration) bool {
	t := time.NewTimer(d)
	defer t.Stop()
	select {
	case <-ctx.Done():
		return false
	case <-t.C:
		return true
	}
}

// ErrContract marks a message that can never be sent or handled as it is
// (it fails its schema, or carries a major version this code doesn't
// speak). Any other error (storage, say) is worth retrying.
var ErrContract = errors.New("violates the contract")

// Handles reports whether Process would act on raw: false for another
// product's envelope, a type this lane has no handler for, or one that belongs
// on another topic. The Pub/Sub push route keeps those instead of dropping them.
func (c *Consumer) Handles(raw []byte) bool {
	_, err := c.unwrap(raw)
	return !errors.Is(err, errNotOurs)
}

// errNotOurs marks a message this consumer skips without a word: the lanes
// are shared, so most messages on them belong to someone else.
var errNotOurs = errors.New("not handled here")

func (c *Consumer) unwrap(raw []byte) (*Envelope, error) {
	// Read the type first: other products' envelopes are not ours to validate.
	var head struct {
		Type string `json:"type"`
	}
	if json.Unmarshal(raw, &head) != nil || !strings.HasPrefix(head.Type, Product) {
		return nil, errNotOurs
	}
	if _, ok := c.handlers[head.Type]; !ok || TopicFor[head.Type] != c.topic {
		return nil, errNotOurs
	}
	if err := c.contract.Validate("envelope", raw); err != nil {
		return nil, fmt.Errorf("%w: envelope: %v", ErrContract, err)
	}
	var env Envelope
	if err := json.Unmarshal(raw, &env); err != nil {
		return nil, fmt.Errorf("%w: envelope: %v", ErrContract, err)
	}
	if major, _, _ := strings.Cut(env.Version, "."); major != supportedMajor {
		return nil, fmt.Errorf("%w: unsupported envelope version %s", ErrContract, env.Version)
	}
	return &env, nil
}

// load resolves the payload (the claim-check) and validates it.
func (c *Consumer) load(ctx context.Context, env *Envelope) (json.RawMessage, error) {
	data := env.Data
	if env.DataRef != nil {
		var err error
		if data, err = c.blobs.Get(ctx, env.DataRef.Key); err != nil {
			return nil, err
		}
	}
	if err := c.contract.Validate(env.Type, data); err != nil {
		return nil, fmt.Errorf("%w: %s: %v", ErrContract, env.Type, err)
	}
	return data, nil
}
