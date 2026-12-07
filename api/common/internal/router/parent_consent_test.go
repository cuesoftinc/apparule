package router

import (
	"strings"
	"testing"

	"github.com/cuesoftinc/apparule/api/common/internal/handler"
)

// Every write the API serves is sorted: held until a parent or guardian
// approves a 13 to 17 account, or open to it. A new write route in neither
// list fails here, so nobody adds a way to post, message, be measured or order
// that skips the parent's approval.
func TestEveryWriteRouteIsSortedForParentConsent(t *testing.T) {
	served := map[string]bool{}
	for _, pattern := range Routes(&handler.Handlers{}) {
		served[pattern] = true
		if strings.HasPrefix(pattern, "GET ") {
			if parentHeld[pattern] {
				t.Errorf("%s is a read and is never held", pattern)
			}
			continue
		}
		switch {
		case parentHeld[pattern] && parentOpen[pattern]:
			t.Errorf("%s is both held and open", pattern)
		case !parentHeld[pattern] && !parentOpen[pattern]:
			t.Errorf("%s is a write in neither parentHeld nor parentOpen", pattern)
		}
	}
	for _, list := range []map[string]bool{parentHeld, parentOpen} {
		for pattern := range list {
			if !served[pattern] {
				t.Errorf("%s is listed but not served", pattern)
			}
		}
	}
	if len(parentHeld) < 40 {
		t.Fatalf("only %d held routes were read", len(parentHeld))
	}
}
