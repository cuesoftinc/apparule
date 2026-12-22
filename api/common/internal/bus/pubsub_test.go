package bus

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"strings"
	"sync"
	"testing"
	"time"

	"cloud.google.com/go/pubsub/v2"
	"cloud.google.com/go/pubsub/v2/apiv1/pubsubpb"
	"github.com/google/uuid"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/status"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
)

const emulatorProject = "apparule-test"

// emulatorClient skips unless a Pub/Sub emulator is running (CI starts one and
// sets PUBSUB_EMULATOR_HOST; the Google client then talks to it without
// credentials).
func emulatorClient(t *testing.T) *pubsub.Client {
	t.Helper()
	if os.Getenv("PUBSUB_EMULATOR_HOST") == "" {
		t.Skip("PUBSUB_EMULATOR_HOST is not set; no Pub/Sub emulator to test against")
	}
	client, err := pubsub.NewClient(context.Background(), emulatorProject)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { _ = client.Close() })
	return client
}

// pullFrom creates the topic and a pull subscription on it, with ordering on.
func pullFrom(t *testing.T, client *pubsub.Client, topic string) *pubsub.Subscriber {
	t.Helper()
	ctx := context.Background()
	if _, err := client.TopicAdminClient.CreateTopic(ctx, &pubsubpb.Topic{Name: fmt.Sprintf("projects/%s/topics/%s", emulatorProject, topic)}); err != nil {
		t.Fatal(err)
	}
	sub := topic + "-pull"
	if _, err := client.SubscriptionAdminClient.CreateSubscription(ctx, &pubsubpb.Subscription{
		Name:                  fmt.Sprintf("projects/%s/subscriptions/%s", emulatorProject, sub),
		Topic:                 fmt.Sprintf("projects/%s/topics/%s", emulatorProject, topic),
		EnableMessageOrdering: true,
	}); err != nil {
		t.Fatal(err)
	}
	return client.Subscriber(sub)
}

func receive(t *testing.T, sub *pubsub.Subscriber, n int) []*pubsub.Message {
	t.Helper()
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	var mu sync.Mutex
	var got []*pubsub.Message
	err := sub.Receive(ctx, func(_ context.Context, m *pubsub.Message) {
		mu.Lock()
		defer mu.Unlock()
		got = append(got, m)
		m.Ack()
		if len(got) == n {
			cancel()
		}
	})
	if err != nil || len(got) != n {
		t.Fatalf("received %d of %d messages: %v", len(got), n, err)
	}
	return got
}

// memBlobs is the claim-check storage in memory.
type memBlobs struct {
	mu      sync.Mutex
	objects map[string][]byte
}

func (m *memBlobs) Bucket() string { return "b" }
func (m *memBlobs) Prefix() string { return "apparule/test" }
func (m *memBlobs) Put(_ context.Context, key string, data []byte, _ string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.objects[key] = data
	return nil
}
func (m *memBlobs) Get(_ context.Context, key string) ([]byte, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if d, ok := m.objects[key]; ok {
		return d, nil
	}
	return nil, fs.ErrNotExist
}

func measuredData(t *testing.T) json.RawMessage {
	t.Helper()
	var env struct {
		Data json.RawMessage `json:"data"`
	}
	if err := json.Unmarshal(example(t, "capture.measured"), &env); err != nil {
		t.Fatal(err)
	}
	return env.Data
}

func TestPubSubProducerPublishesTheEnvelopeWithAttributesAndOrderingKey(t *testing.T) {
	client := emulatorClient(t)
	prefix := "apparule-" + strings.ReplaceAll(uuid.NewString()[:8], "-", "")
	results := pullFrom(t, client, prefix+"-results")

	contract, err := kafka.LoadContract()
	if err != nil {
		t.Fatal(err)
	}
	blobs := &memBlobs{objects: map[string][]byte{}}
	ctx := context.Background()
	producer, err := NewPubSubProducer(ctx, config.PubSub{Project: emulatorProject, TopicPrefix: prefix}, contract, blobs)
	if err != nil {
		t.Fatal(err)
	}
	defer producer.Close()

	const requestID = "7c1d2e3f-4a5b-4c6d-8e9f-0a1b2c3d4e5f"
	msg, err := producer.Message(ctx, kafka.EventCaptureMeasured, "session-1", requestID, measuredData(t))
	if err != nil {
		t.Fatal(err)
	}
	if err := producer.Write(ctx, msg); err != nil {
		t.Fatal(err)
	}
	got := receive(t, results, 1)[0]
	if string(got.Data) != string(msg.Value) {
		t.Fatalf("data = %s, want the envelope %s", got.Data, msg.Value)
	}
	want := map[string]string{"type": kafka.EventCaptureMeasured, "request_id": requestID, "schema_version": "1.0", "product": "apparule"}
	if fmt.Sprint(got.Attributes) != fmt.Sprint(want) {
		t.Fatalf("attributes = %v, want %v", got.Attributes, want)
	}
	if got.OrderingKey != "session-1" {
		t.Fatalf("ordering key %q, want the Kafka key", got.OrderingKey)
	}

	// The envelope a subscriber receives opens through the shared routine.
	handled := 0
	router := kafka.NewRouter(kafka.TopicResults, map[string]kafka.Handler{kafka.EventCaptureMeasured: func(_ context.Context, data json.RawMessage) error {
		handled++
		return nil
	}}, nil, contract, blobs)
	if !router.Process(ctx, got.Data) || handled != 1 {
		t.Fatalf("the published envelope was not handled (handled=%d)", handled)
	}
}

func TestPubSubProducerKeepsAKeysMessagesInOrder(t *testing.T) {
	client := emulatorClient(t)
	prefix := "apparule-" + strings.ReplaceAll(uuid.NewString()[:8], "-", "")
	requests := pullFrom(t, client, prefix+"-requests")
	contract, _ := kafka.LoadContract()
	ctx := context.Background()
	producer, err := NewPubSubProducer(ctx, config.PubSub{Project: emulatorProject, TopicPrefix: prefix}, contract, &memBlobs{objects: map[string][]byte{}})
	if err != nil {
		t.Fatal(err)
	}
	defer producer.Close()
	var msgs []kafka.Message
	for i := range 5 {
		msgs = append(msgs, kafka.Message{Event: kafka.EventOrdersTransition, Topic: kafka.TopicRequests, Key: "order-1", Value: []byte(fmt.Sprintf(`{"n":%d}`, i))})
	}
	if err := producer.Write(ctx, msgs...); err != nil {
		t.Fatal(err)
	}
	for i, m := range receive(t, requests, 5) {
		if string(m.Data) != fmt.Sprintf(`{"n":%d}`, i) {
			t.Fatalf("message %d arrived as %s: order lost", i, m.Data)
		}
	}
}

func TestPubSubProducerFailsPerMessageWhenTheTopicIsMissing(t *testing.T) {
	emulatorClient(t)
	contract, _ := kafka.LoadContract()
	producer, err := NewPubSubProducer(context.Background(), config.PubSub{Project: emulatorProject, TopicPrefix: "apparule-absent-" + uuid.NewString()[:8]}, contract, &memBlobs{objects: map[string][]byte{}})
	if err != nil {
		t.Fatal(err)
	}
	defer producer.Close()
	ctx, cancel := context.WithTimeout(context.Background(), 20*time.Second)
	defer cancel()
	msg := kafka.Message{Event: kafka.EventCaptureReady, Topic: kafka.TopicRequests, Key: "k", Value: []byte(`{}`)}
	// No ack, so an error: the outbox must not mark the row published.
	err = producer.Write(ctx, msg)
	var werrs kafka.WriteErrors
	if !errors.As(err, &werrs) || len(werrs) != 1 || werrs[0] == nil {
		t.Fatalf("a publish to a topic that does not exist reported %v", err)
	}
	if kafka.IsPermanent(werrs[0]) {
		t.Fatal("a missing topic is the IaC being late, not a message that can never be sent")
	}
}

func TestAttributesOmitAnEmptyRequestID(t *testing.T) {
	attrs := attributes(kafka.Message{Event: kafka.EventCaptureReady})
	if _, ok := attrs["request_id"]; ok {
		t.Fatal("an empty request_id must not be an attribute")
	}
	if attrs["type"] != "apparule.capture.ready" || attrs["product"] != "apparule" || attrs["schema_version"] != "1.0" {
		t.Fatalf("attributes: %v", attrs)
	}
}

func TestOnlyMessagesPubSubWillNeverAcceptArePermanent(t *testing.T) {
	for _, tc := range []struct {
		err  error
		want bool
	}{
		{pubsub.ErrOversizedMessage, true},
		{fmt.Errorf("publish: %w", status.Error(codes.InvalidArgument, "bad")), true},
		{status.Error(codes.NotFound, "no topic"), false},
		{status.Error(codes.Unavailable, "away"), false},
		{errors.New("context deadline exceeded"), false},
	} {
		if got := permanent(tc.err); got != tc.want {
			t.Errorf("permanent(%v) = %v, want %v", tc.err, got, tc.want)
		}
	}
}
