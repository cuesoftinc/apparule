package main

import (
	"context"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
)

func TestLiveSettleDrainsOnlyTheResultsLane(t *testing.T) {
	uploads := &fakeLane{topic: kafka.TopicUploads, caught: true}
	results := &fakeLane{topic: kafka.TopicResults, caught: true}
	settle := liveSettle([]lane{uploads, results})
	settle(context.Background())
	settle(context.Background())
	if len(uploads.budgets) != 0 || len(results.budgets) != 2 {
		t.Fatalf("drains: uploads %d, results %d", len(uploads.budgets), len(results.budgets))
	}
	if results.budgets[0] != liveSettleBudget {
		t.Fatalf("budget %v", results.budgets[0])
	}
	if liveSettle([]lane{uploads}) != nil {
		t.Fatal("a settle without a results lane")
	}
}
