package app

import (
	"context"
	"encoding/json"
	"errors"
	"testing"

	"github.com/alicebob/miniredis/v2"
	"github.com/redis/go-redis/v9"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/readcache"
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

// A consumer or a job that changes what readers see drops the read cache after it.
func TestConsumersAndJobsDropTheReadCache(t *testing.T) {
	mr := miniredis.RunT(t)
	cache := readcache.New(redis.NewClient(&redis.Options{Addr: mr.Addr()}), "t")
	ctx := context.Background()
	warm := func() { cache.Put(ctx, cache.Get(ctx, "post", "", "p"), 0, []byte("x")) }
	hit := func() bool { return cache.Get(ctx, "post", "", "p").Hit }

	warm()
	_ = dropCacheAfterConsumer(cache, func(context.Context, json.RawMessage) error { return errors.New("retry") })(ctx, nil)
	if !hit() {
		t.Fatal("a message that failed and will be retried dropped the cache")
	}
	_ = dropCacheAfterConsumer(cache, func(context.Context, json.RawMessage) error { return nil })(ctx, nil)
	if hit() {
		t.Fatal("a handled message left the cache")
	}
	warm()
	_ = dropCacheAfterJob(cache, func(context.Context) error { return errors.New("half done") })(ctx)
	if hit() {
		t.Fatal("a job left the cache")
	}
}
