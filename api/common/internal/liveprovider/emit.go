package liveprovider

import (
	"context"
	"encoding/json"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
)

// KafkaEmitter sends live.state on the results lane, through whichever bus
// driver the producer is (Kafka or Pub/Sub).
type KafkaEmitter struct {
	Producer kafka.Sender
}

func (e KafkaEmitter) Emit(ctx context.Context, requestID string, msg StateMessage) error {
	data, err := json.Marshal(msg)
	if err != nil {
		return err
	}
	m, err := e.Producer.Message(ctx, kafka.EventLiveState, msg.StreamID, requestID, data)
	if err != nil {
		return err
	}
	return e.Producer.Write(ctx, m)
}
