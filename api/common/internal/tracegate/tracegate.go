// Package tracegate keeps dd-trace-go from posting to an agent that is not there.
// Import it blank from cmd/liveprovider; its init must run before the tracer start Orchestrion adds to package main's init.
package tracegate

import (
	"net"
	"os"
	"time"
)

const (
	agentAddr  = "127.0.0.1:8126"
	agentWait  = 30 * time.Second
	agentRetry = 250 * time.Millisecond
)

// Disabled reports whether the tracer must stay off: the agent datadog-init runs in the container is expected
// only when DD_API_KEY is set, and the tracer reads the agent address from DD_TRACE_AGENT_URL or DD_AGENT_HOST when they are.
func Disabled(getenv func(string) string, reachable func() bool, now func() time.Time, sleep func(time.Duration)) bool {
	if getenv("DD_TRACE_ENABLED") == "false" {
		return false
	}
	if getenv("DD_TRACE_AGENT_URL") != "" || getenv("DD_AGENT_HOST") != "" {
		return false
	}
	if getenv("DD_API_KEY") == "" {
		return true
	}
	deadline := now().Add(agentWait)
	for !reachable() {
		if !now().Before(deadline) {
			return true
		}
		sleep(agentRetry)
	}
	return false
}

func reachable() bool {
	c, err := net.DialTimeout("tcp", agentAddr, time.Second)
	if err != nil {
		return false
	}
	_ = c.Close()
	return true
}

func init() {
	if Disabled(os.Getenv, reachable, time.Now, time.Sleep) {
		_ = os.Setenv("DD_TRACE_ENABLED", "false")
		_ = os.Setenv("DD_PROFILING_ENABLED", "false")
	}
}
