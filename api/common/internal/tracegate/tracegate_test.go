package tracegate

import (
	"testing"
	"time"
)

func env(m map[string]string) func(string) string { return func(k string) string { return m[k] } }

func TestDisabled(t *testing.T) {
	clock := time.Unix(0, 0)
	now := func() time.Time { return clock }
	sleep := func(d time.Duration) { clock = clock.Add(d) }
	never := func() bool { return false }
	always := func() bool { return true }

	cases := []struct {
		name  string
		env   map[string]string
		up    func() bool
		want  bool
		slept bool
	}{
		{"no key, no agent expected", map[string]string{}, never, true, false},
		{"key and agent up", map[string]string{"DD_API_KEY": "k"}, always, false, false},
		{"key but agent never starts", map[string]string{"DD_API_KEY": "k"}, never, true, true},
		{"explicit agent url is left alone", map[string]string{"DD_TRACE_AGENT_URL": "http://a:8126"}, never, false, false},
		{"explicit agent host is left alone", map[string]string{"DD_AGENT_HOST": "a"}, never, false, false},
		{"already off", map[string]string{"DD_TRACE_ENABLED": "false"}, never, false, false},
	}
	for _, c := range cases {
		clock = time.Unix(0, 0)
		if got := Disabled(env(c.env), c.up, now, sleep); got != c.want {
			t.Errorf("%s: Disabled = %v, want %v", c.name, got, c.want)
		}
		if c.slept && clock.Sub(time.Unix(0, 0)) < agentWait {
			t.Errorf("%s: gave up after %v, before the %v window", c.name, clock.Sub(time.Unix(0, 0)), agentWait)
		}
		if !c.slept && !clock.Equal(time.Unix(0, 0)) {
			t.Errorf("%s: waited %v with nothing to wait for", c.name, clock.Sub(time.Unix(0, 0)))
		}
	}
}

func TestDisabledAgentStartsLate(t *testing.T) {
	clock := time.Unix(0, 0)
	up := func() bool { return clock.After(time.Unix(5, 0)) }
	got := Disabled(env(map[string]string{"DD_API_KEY": "k"}), up, func() time.Time { return clock }, func(d time.Duration) { clock = clock.Add(d) })
	if got {
		t.Fatal("an agent that comes up after 5 s inside the window must keep tracing on")
	}
}
