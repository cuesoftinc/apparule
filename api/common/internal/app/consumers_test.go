package app

import (
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// Every handler sits on the lane its event travels on, or the consumer would never see it.
func TestConsumersListenOnTheirEventsLane(t *testing.T) {
	a := &App{Services: &service.Services{}}
	consumers, failures := a.Consumers()
	for topic, handlers := range consumers {
		for event := range handlers {
			if kafka.TopicFor[event] != topic {
				t.Errorf("%s is handled on %s but travels on %s", event, topic, kafka.TopicFor[event])
			}
		}
	}
	if consumers[kafka.TopicRequests][kafka.EventSocialPostTagRequested] == nil || failures[kafka.EventSocialPostTagRequested] == nil {
		t.Error("common does not consume its own post tagging requests")
	}
}
