package bus

import (
	"context"
	"errors"
	"fmt"

	"cloud.google.com/go/pubsub/v2"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
)

// product is the "product" attribute of every message this service publishes.
const product = "apparule"

// laneTopic is the topic id of each lane under PUBSUB_TOPIC_PREFIX (Pub/Sub
// ids cannot hold dots, so cuelabs.uploads becomes <prefix>-uploads).
var laneTopic = map[string]string{
	kafka.TopicUploads:  "uploads",
	kafka.TopicRequests: "requests",
	kafka.TopicResults:  "results",
}

// PubSubProducer publishes envelopes to Pub/Sub; the outbox publisher and the
// live provider use it. The message data is the envelope's JSON, unchanged; the
// ordering key is the Kafka key, so what stays in order on Kafka stays in order
// on a subscription that has ordering on.
type PubSubProducer struct {
	*kafka.Builder
	client *pubsub.Client
	topics map[string]*pubsub.Publisher
	// dead is <prefix>-dead-letter, where a refused push is kept (Hold).
	dead *pubsub.Publisher
}

func NewPubSubProducer(ctx context.Context, cfg config.PubSub, contract *kafka.Contract, blobs kafka.Blobs) (*PubSubProducer, error) {
	if cfg.Project == "" {
		return nil, errors.New("pubsub: no project")
	}
	client, err := pubsub.NewClient(ctx, cfg.Project)
	if err != nil {
		return nil, fmt.Errorf("pubsub client: %w", err)
	}
	topics := map[string]*pubsub.Publisher{}
	for lane, suffix := range laneTopic {
		pub := client.Publisher(cfg.TopicPrefix + "-" + suffix)
		pub.EnableMessageOrdering = true
		topics[lane] = pub
	}
	dead := client.Publisher(cfg.TopicPrefix + "-" + deadLetterSuffix)
	return &PubSubProducer{Builder: kafka.NewBuilder(contract, blobs), client: client, topics: topics, dead: dead}, nil
}

// deadLetterSuffix is the dead-letter topic under PUBSUB_TOPIC_PREFIX; its
// hold subscription keeps every message for 7 days and is never pulled.
const deadLetterSuffix = "dead-letter"

// Hold publishes a refused push to the dead-letter topic and returns the held
// copy's message ID once Pub/Sub has accepted it (bus.Hold).
func (p *PubSubProducer) Hold(ctx context.Context, data []byte, attrs map[string]string) (string, error) {
	return p.dead.Publish(ctx, &pubsub.Message{Data: data, Attributes: attrs}).Get(ctx)
}

// Write publishes the batch and returns once Pub/Sub has accepted every
// message (its publish result), so the outbox marks a row published only after
// the ack. A failure is a kafka.WriteErrors with each message's own outcome:
// the ones accepted are marked, a refusal that can never change (invalid or
// too large) is marked permanent, and the rest wait for the next pass. An
// ordered publish that failed pauses its key until ResumePublish, which is
// called here so the retry in the next pass can go.
func (p *PubSubProducer) Write(ctx context.Context, msgs ...kafka.Message) error {
	results := make([]*pubsub.PublishResult, len(msgs))
	for i, m := range msgs {
		topic, ok := p.topics[m.Topic]
		if !ok {
			return fmt.Errorf("%w: no topic for lane %s", kafka.ErrContract, m.Topic)
		}
		results[i] = topic.Publish(ctx, &pubsub.Message{Data: m.Value, Attributes: attributes(m), OrderingKey: m.Key})
	}
	outcomes := make(kafka.WriteErrors, len(msgs))
	failed := false
	for i, res := range results {
		if _, err := res.Get(ctx); err != nil {
			failed = true
			err = fmt.Errorf("publish %s: %w", msgs[i].Event, err)
			if permanent(err) {
				err = kafka.MarkPermanent(err)
			}
			outcomes[i] = err
			if msgs[i].Key != "" {
				p.topics[msgs[i].Topic].ResumePublish(msgs[i].Key)
			}
		}
	}
	if !failed {
		return nil
	}
	return outcomes
}

// permanent says Pub/Sub refused this message for a reason that sending it
// again will not change: a message it can never accept.
func permanent(err error) bool {
	if errors.Is(err, pubsub.ErrOversizedMessage) {
		return true
	}
	switch status.Code(err) {
	case codes.InvalidArgument, codes.OutOfRange:
		return true
	}
	return false
}

// attributes are what a subscription filter and a reader can see without
// opening the envelope.
func attributes(m kafka.Message) map[string]string {
	attrs := map[string]string{
		"type":           m.Event,
		"schema_version": kafka.EnvelopeVersion,
		"product":        product,
	}
	if m.RequestID != "" {
		attrs["request_id"] = m.RequestID
	}
	return attrs
}

func (p *PubSubProducer) Close() error {
	for _, t := range p.topics {
		t.Stop()
	}
	if p.dead != nil {
		p.dead.Stop()
	}
	return p.client.Close()
}
