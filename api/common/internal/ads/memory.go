package ads

import (
	"context"
	"errors"
	"sync"
	"time"
)

// Memory is Counters in process memory: tests and a local run without Redis.
// A deployment never uses it; with no Counters at all nothing is served.
type Memory struct {
	mu     sync.Mutex
	claims map[string]bool
	freq   map[string]int
	counts map[string]*Delta
	seen   map[string]map[string]bool
	// Down makes every call fail, as an unreachable Redis does.
	Down bool
}

func NewMemory() *Memory {
	return &Memory{claims: map[string]bool{}, freq: map[string]int{}, counts: map[string]*Delta{}, seen: map[string]map[string]bool{}}
}

var errDown = errors.New("counters are down")

func (m *Memory) Claim(_ context.Context, serveID, kind string, _ time.Duration) (bool, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.Down {
		return false, errDown
	}
	k := serveID + "|" + kind
	if m.claims[k] {
		return false, nil
	}
	m.claims[k] = true
	return true, nil
}

func (m *Memory) Frequency(_ context.Context, viewerID, campaignID, placement, day string) (int, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.Down {
		return 0, errDown
	}
	k := viewerID + "|" + campaignID + "|" + placement + "|" + day
	m.freq[k]++
	return m.freq[k], nil
}

func (m *Memory) Count(_ context.Context, campaignID, placement, day, kind, viewerID string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.Down {
		return errDown
	}
	k := campaignID + "|" + placement + "|" + day
	d := m.counts[k]
	if d == nil {
		d = &Delta{CampaignID: campaignID, Placement: placement, Day: day}
		m.counts[k] = d
	}
	if m.seen[k] == nil {
		m.seen[k] = map[string]bool{}
	}
	switch kind {
	case EventImpression:
		d.Impressions++
		m.seen[k][viewerID] = true
		d.Reach = int64(len(m.seen[k]))
	case EventClick:
		d.Clicks++
	}
	return nil
}

func (m *Memory) Drain(_ context.Context) ([]Delta, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.Down {
		return nil, errDown
	}
	var out []Delta
	for k, d := range m.counts {
		out = append(out, *d)
		delete(m.counts, k) // the distinct-viewer sets stay for the day
	}
	return out, nil
}

func (m *Memory) Ping(context.Context) error {
	if m.Down {
		return errDown
	}
	return nil
}
