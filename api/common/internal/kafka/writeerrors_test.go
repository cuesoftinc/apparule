package kafka

import (
	"errors"
	"testing"

	kgo "github.com/segmentio/kafka-go"
)

func TestKafkaWriteErrorsKeepEachMessagesOutcomeAndMarkRefusalsPermanent(t *testing.T) {
	err := fromKafkaErrors(kgo.WriteErrors{nil, kgo.MessageSizeTooLarge, kgo.NotLeaderForPartition})
	var werrs WriteErrors
	if !errors.As(err, &werrs) || len(werrs) != 3 {
		t.Fatalf("want 3 outcomes, got %v", err)
	}
	if werrs[0] != nil || !IsPermanent(werrs[1]) || IsPermanent(werrs[2]) || !errors.Is(werrs[2], kgo.NotLeaderForPartition) {
		t.Fatalf("outcomes: %v", werrs)
	}
	boom := errors.New("dial failed")
	if got := fromKafkaErrors(boom); got != boom {
		t.Fatalf("a failure that is not per message passes through: %v", got)
	}
}
