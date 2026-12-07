package sweep

import "testing"

func TestJobsIncludeTheLiveAndEventSweeps(t *testing.T) {
	jobs := (&Sweeper{}).Jobs()
	for _, name := range []string{"live_reaper", "event_reminders"} {
		if jobs[name] == nil {
			t.Errorf("POST /internal/jobs/%s has no job behind it", name)
		}
	}
}
