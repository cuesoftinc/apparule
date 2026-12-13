package service

import (
	"context"
	"encoding/json"
	"sync"
	"time"
)

// PresenceWindow is how long a viewer counts after the last join or read of
// the stream; the app reads a live room every 3 s while it is open.
const PresenceWindow = 45 * time.Second

// Presence holds a live room's viewers and the pings sent to api/realtime. The
// viewer count lives only here, never in Postgres (data-model.md §7.4).
type Presence interface {
	// Join adds the viewer; first is true the first time the account joins the room.
	Join(ctx context.Context, stream, account string) (first bool, err error)
	// Touch refreshes a viewer who already joined.
	Touch(ctx context.Context, stream, account string) error
	// Count is the viewers seen within the window; Unique is every account that joined.
	Count(ctx context.Context, stream string) (int, error)
	Unique(ctx context.Context, stream string) (int, error)
	// React adds n reactions of a kind (heart, applause, fire) to the room's running totals.
	React(ctx context.Context, stream, kind string, n int) error
	// Reactions is the room's running totals by kind.
	Reactions(ctx context.Context, stream string) (map[string]int, error)
	// Forget drops the room's counters once the stream ended and its totals were stored.
	Forget(ctx context.Context, stream string) error
	// Publish sends a pointer-only frame on the room's channel (`live:<stream id>`).
	Publish(ctx context.Context, stream string, frame any) error
}

// MemoryPresence is the single-process Presence used where no Redis is
// configured (local runs and tests). Pings are kept for tests to read.
type MemoryPresence struct {
	mu     sync.Mutex
	now    func() time.Time
	seen   map[string]map[string]time.Time
	unique map[string]map[string]bool
	react  map[string]map[string]int
	frames []Frame
}

// Frame is a published ping.
type Frame struct {
	Stream string
	Body   map[string]any
}

func NewMemoryPresence(now func() time.Time) *MemoryPresence {
	if now == nil {
		now = time.Now
	}
	return &MemoryPresence{now: now, seen: map[string]map[string]time.Time{}, unique: map[string]map[string]bool{}, react: map[string]map[string]int{}}
}

func (m *MemoryPresence) React(_ context.Context, stream, kind string, n int) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.react[stream] == nil {
		m.react[stream] = map[string]int{}
	}
	m.react[stream][kind] += n
	return nil
}

func (m *MemoryPresence) Reactions(_ context.Context, stream string) (map[string]int, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	out := make(map[string]int, len(m.react[stream]))
	for k, v := range m.react[stream] {
		out[k] = v
	}
	return out, nil
}

func (m *MemoryPresence) Join(_ context.Context, stream, account string) (bool, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if m.seen[stream] == nil {
		m.seen[stream], m.unique[stream] = map[string]time.Time{}, map[string]bool{}
	}
	m.seen[stream][account] = m.now()
	first := !m.unique[stream][account]
	m.unique[stream][account] = true
	return first, nil
}

func (m *MemoryPresence) Touch(_ context.Context, stream, account string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	if _, ok := m.seen[stream][account]; ok {
		m.seen[stream][account] = m.now()
	}
	return nil
}

func (m *MemoryPresence) Count(_ context.Context, stream string) (int, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	n, cutoff := 0, m.now().Add(-PresenceWindow)
	for _, at := range m.seen[stream] {
		if at.After(cutoff) {
			n++
		}
	}
	return n, nil
}

func (m *MemoryPresence) Unique(_ context.Context, stream string) (int, error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	return len(m.unique[stream]), nil
}

func (m *MemoryPresence) Forget(_ context.Context, stream string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	delete(m.seen, stream)
	delete(m.unique, stream)
	delete(m.react, stream)
	return nil
}

func (m *MemoryPresence) Publish(_ context.Context, stream string, frame any) error {
	raw, _ := json.Marshal(frame)
	var body map[string]any
	_ = json.Unmarshal(raw, &body)
	m.mu.Lock()
	defer m.mu.Unlock()
	m.frames = append(m.frames, Frame{Stream: stream, Body: body})
	return nil
}

// Frames returns the pings published so far.
func (m *MemoryPresence) Frames() []Frame {
	m.mu.Lock()
	defer m.mu.Unlock()
	return append([]Frame(nil), m.frames...)
}

var defaultPresence = NewMemoryPresence(nil)

func (s *Services) presence() Presence {
	if s.Presence != nil {
		return s.Presence
	}
	return defaultPresence
}
