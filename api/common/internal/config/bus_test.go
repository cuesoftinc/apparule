package config

import (
	"encoding/base64"
	"strings"
	"testing"
)

// busEnv sets everything Load needs besides the bus, and clears the bus.
func busEnv(t *testing.T) {
	t.Helper()
	for k, v := range map[string]string{
		"DATABASE_URL": "postgres://x", "STORAGE_BUCKET": "b", "STORAGE_PREFIX": "p",
		"UPLOAD_TICKET_PRIVATE_KEY": "k1:" + base64.RawURLEncoding.EncodeToString([]byte(strings.Repeat("s", 32))),
		"BUS_DRIVER":                "", "KAFKA_BROKERS": "", "PUBSUB_PROJECT": "", "GOOGLE_CLOUD_PROJECT": "",
		"PUBSUB_TOPIC_PREFIX": "", "PUBSUB_PUSH_INVOKERS": "", "PUBSUB_PUSH_CONCURRENCY": "",
		"WAKE_COMMERCE_URL": "", "WAKE_SEGMENTATION_URL": "", "WAKE_MEDIA_URL": "", "WAKE_LIVE_URL": "", "WAKE_TRYON_URL": "",
	} {
		t.Setenv(k, v)
	}
}

func TestBusDriverDefaultsToKafkaAndStillNeedsBrokers(t *testing.T) {
	busEnv(t)
	if _, err := Load(); err == nil || !strings.Contains(err.Error(), "KAFKA_BROKERS") {
		t.Fatalf("kafka without brokers: %v", err)
	}
	t.Setenv("KAFKA_BROKERS", "a:9092, b:9092")
	t.Setenv("WAKE_COMMERCE_URL", "https://commerce")
	cfg, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	if cfg.BusDriver != DriverKafka || len(cfg.Kafka.Brokers) != 2 || cfg.Wake.Commerce != "https://commerce" {
		t.Fatalf("defaults: %q %v %q", cfg.BusDriver, cfg.Kafka.Brokers, cfg.Wake.Commerce)
	}
}

func TestPubSubNeedsNoKafkaAndReadsNoSettleWake(t *testing.T) {
	busEnv(t)
	t.Setenv("BUS_DRIVER", "pubsub")
	t.Setenv("GOOGLE_CLOUD_PROJECT", "proj")
	t.Setenv("PUBSUB_PUSH_INVOKERS", " a@p.iam.gserviceaccount.com, b@p.iam.gserviceaccount.com ")
	t.Setenv("WAKE_COMMERCE_URL", "https://commerce")
	t.Setenv("WAKE_LIVE_URL", "https://live")
	cfg, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	if cfg.PubSub.Project != "proj" || cfg.PubSub.TopicPrefix != "apparule" || cfg.PushConcurrency != 2 || len(cfg.PushInvokers) != 2 {
		t.Fatalf("pubsub settings: %+v %d %v", cfg.PubSub, cfg.PushConcurrency, cfg.PushInvokers)
	}
	if len(cfg.Kafka.Brokers) != 0 || cfg.Wake.Commerce != "" {
		t.Fatalf("pubsub reads no Kafka or settle wake: %+v %+v", cfg.Kafka, cfg.Wake)
	}
	if cfg.Wake.Live != "https://live" {
		t.Fatalf("the live forward target is not a bus wake and stays: %+v", cfg.Wake)
	}

	t.Setenv("PUBSUB_PROJECT", "own")
	t.Setenv("PUBSUB_TOPIC_PREFIX", "x")
	t.Setenv("PUBSUB_PUSH_CONCURRENCY", "5")
	if cfg, err = Load(); err != nil || cfg.PubSub.Project != "own" || cfg.PubSub.TopicPrefix != "x" || cfg.PushConcurrency != 5 {
		t.Fatalf("explicit settings: %+v %d %v", cfg.PubSub, cfg.PushConcurrency, err)
	}
}

func TestPubSubNeedsAProject(t *testing.T) {
	busEnv(t)
	t.Setenv("BUS_DRIVER", "pubsub")
	if _, err := Load(); err == nil || !strings.Contains(err.Error(), "PUBSUB_PROJECT") {
		t.Fatalf("want a project error, got %v", err)
	}
}

func TestAnUnknownBusDriverFails(t *testing.T) {
	busEnv(t)
	t.Setenv("BUS_DRIVER", "nats")
	t.Setenv("KAFKA_BROKERS", "a:9092")
	if _, err := Load(); err == nil || !strings.Contains(err.Error(), "BUS_DRIVER") {
		t.Fatalf("want a driver error, got %v", err)
	}
}
