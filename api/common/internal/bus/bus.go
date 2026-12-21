// Package bus holds the Pub/Sub driver of the message bus (BUS_DRIVER=pubsub)
// and the choice between it and Kafka. The envelope, the claim-check, the
// contract and the one routine that handles a received message stay in
// package kafka and are shared: on Kafka a consumer loop reads each lane, on
// Pub/Sub a push subscription calls the same routine over HTTP (push.go).
package bus

import (
	"context"
	"fmt"
	"io"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
)

// Producer is a bus driver's producer: kafka.Sender plus Close.
type Producer interface {
	kafka.Sender
	io.Closer
}

// NewProducer builds the producer of the configured driver. It reads no Kafka
// setting and builds no Kafka client on pubsub.
func NewProducer(ctx context.Context, cfg *config.Config, contract *kafka.Contract, blobs kafka.Blobs) (Producer, error) {
	switch cfg.BusDriver {
	case config.DriverKafka:
		return kafka.NewProducer(cfg.Kafka, contract, blobs)
	case config.DriverPubSub:
		return NewPubSubProducer(ctx, cfg.PubSub, contract, blobs)
	}
	return nil, fmt.Errorf("unknown BUS_DRIVER %q", cfg.BusDriver)
}
